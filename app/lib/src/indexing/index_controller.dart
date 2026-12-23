import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;
import 'package:shared_preferences/shared_preferences.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../backup/backup_controller.dart';
import '../backup/backup_settings.dart';
import '../backup/backup_store.dart';
import 'image_model_source.dart';
import 'index_platform.dart' as platform;
import 'index_source.dart';
import 'indexer.dart';

/// Whether this device can index photos at all.
final indexSupportedProvider = Provider<bool>((ref) => platform.indexSupported);

final imageModelSourceProvider = Provider<ImageModelSource>(
  (ref) => platform.createImageModelSource(),
);

/// Turns a JPEG into the model's input. Decoding runs off the main
/// thread so scrolling stays smooth while photos are indexed.
final imagePrepareProvider =
    Provider<FutureOr<Float32List> Function(Uint8List jpeg)>(
      (ref) =>
          (jpeg) => compute(imageInput, jpeg),
    );

const _enabledKey = 'index.enabled';

/// Whether the user has turned the search index on. Off until they do.
final indexEnabledProvider = AsyncNotifierProvider<IndexEnabled, bool>(
  IndexEnabled.new,
);

class IndexEnabled extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async =>
      (await SharedPreferences.getInstance()).getBool(_enabledKey) ?? false;

  Future<void> set(bool enabled) async {
    await (await SharedPreferences.getInstance()).setBool(_enabledKey, enabled);
    state = AsyncData(enabled);
  }
}

enum IndexPhase {
  /// This device cannot index (a browser, a desktop).
  unsupported,

  /// The user has not turned the search index on.
  off,

  /// The session is over; indexing resumes after signing in.
  sessionEnded,

  /// The model, or pictures that are only on the server, need a
  /// download and the phone is not on Wi-Fi.
  waitingForWifi,

  /// Fetching the model.
  downloading,

  /// Loading the model into memory.
  preparing,

  /// Working through the photos.
  running,

  /// Every photo that can be indexed has been.
  upToDate,

  /// Something went wrong; see [IndexStatus.error].
  failed,
}

class IndexStatus {
  const IndexStatus({
    required this.phase,
    this.total = 0,
    this.indexed = 0,
    this.skipped = 0,
    this.received = 0,
    this.error,
  });

  final IndexPhase phase;

  /// Photos and videos in the account.
  final int total;

  /// How many of them can be found by search.
  final int indexed;

  /// Left out because no copy of the picture could be read.
  final int skipped;

  /// Bytes of the model downloaded so far.
  final int received;

  /// What went wrong, when [phase] is [IndexPhase.failed].
  final String? error;

  IndexStatus copyWith({
    IndexPhase? phase,
    int? total,
    int? indexed,
    int? skipped,
    int? received,
    String? error,
  }) {
    return IndexStatus(
      phase: phase ?? this.phase,
      total: total ?? this.total,
      indexed: indexed ?? this.indexed,
      skipped: skipped ?? this.skipped,
      received: received ?? this.received,
      error: error,
    );
  }
}

final indexControllerProvider = NotifierProvider<IndexController, IndexStatus>(
  IndexController.new,
);

/// Decides when photos may be indexed and keeps the screen informed.
///
/// Indexing runs while the app is open, when it is turned on and
/// somebody is signed in. Reading photos that are on the phone needs
/// no download; the model and pictures that are only on the server
/// follow backup's Wi-Fi setting.
class IndexController extends Notifier<IndexStatus> {
  Embedder? _embedder;
  Indexer? _indexer;
  Object? _indexerKey;
  Future<void> _queue = Future.value();

  @override
  IndexStatus build() {
    if (!ref.watch(indexSupportedProvider)) {
      return const IndexStatus(phase: IndexPhase.unsupported);
    }

    ref
      ..listen(indexEnabledProvider, (_, next) {
        // Stop at once; the queued evaluation then settles the state.
        if (next.value == false) _indexer?.stop();
        evaluate();
      })
      ..listen(backupSettingsProvider, (_, _) => evaluate())
      ..listen(networkControllerProvider, (_, _) => evaluate())
      ..listen(authControllerProvider, (_, _) => evaluate())
      // Photos that were just backed up are new work.
      ..listen(backupControllerProvider.select((s) => s.phase), (_, next) {
        if (next == BackupPhase.upToDate || next == BackupPhase.retrying) {
          evaluate();
        }
      });

    final lifecycle = AppLifecycleListener(onResume: evaluate);
    ref.onDispose(() {
      lifecycle.dispose();
      _indexer?.stop();
      _embedder?.close().ignore();
    });

    Future.microtask(evaluate);
    return const IndexStatus(phase: IndexPhase.off);
  }

  /// Looks at the current conditions and starts, continues or pauses
  /// indexing accordingly. Calls are run one after another.
  Future<void> evaluate() {
    return _queue = _queue.then((_) async {
      if (!ref.mounted) return;
      try {
        await _evaluate();
      } on Unauthorized {
        if (ref.mounted) state = state.copyWith(phase: IndexPhase.sessionEnded);
      } on ModelCheckFailed {
        _fail('The downloaded model was damaged. Try again.');
      } on ModelDownloadFailed {
        _fail('The model could not be downloaded. Try again.');
      } on ClientException {
        _fail('The server could not be reached. Try again.');
      } on Object catch (e) {
        // Shown as it is: on a phone there is no log to look at.
        _fail('Indexing stopped: $e');
      }
    });
  }

  void _fail(String message) {
    if (!ref.mounted) return;
    state = state.copyWith(phase: IndexPhase.failed, error: message);
  }

  Future<void> _evaluate() async {
    final enabled = await ref.read(indexEnabledProvider.future);
    if (!ref.mounted) return;
    if (!enabled) {
      // The model takes a lot of memory; give it back.
      _embedder?.close().ignore();
      _embedder = null;
      _indexer = null;
      state = state.copyWith(phase: IndexPhase.off);
      return;
    }

    final client = ref.read(nenapuClientProvider);
    final auth = ref.read(authControllerProvider);
    if (client == null || auth is! SignedIn) {
      state = state.copyWith(phase: IndexPhase.sessionEnded);
      return;
    }

    await _count(client, auth.userId);
    if (!ref.mounted) return;
    if (state.indexed >= state.total) {
      state = state.copyWith(phase: IndexPhase.upToDate);
      return;
    }

    final backup = await ref.read(backupSettingsProvider.future);
    if (!ref.mounted) return;
    _wifiOnly = backup.wifiOnly;

    var embedder = _embedder;
    if (embedder == null) {
      final models = ref.read(imageModelSourceProvider);
      final downloaded = await models.downloaded();
      if (!ref.mounted) return;
      if (!downloaded && !_mayDownload()) {
        state = state.copyWith(phase: IndexPhase.waitingForWifi);
        return;
      }
      state = state.copyWith(
        phase: downloaded ? IndexPhase.preparing : IndexPhase.downloading,
        received: 0,
      );
      embedder = await models.load(
        onProgress: (received, total) {
          // One update per megabyte is plenty for a progress line.
          if (!ref.mounted ||
              received ~/ 1000000 == state.received ~/ 1000000) {
            return;
          }
          state = state.copyWith(received: received);
        },
      );
      if (!ref.mounted) {
        embedder.close().ignore();
        return;
      }
      _embedder = embedder;
    }

    final store = await ref.read(backupStoreProvider.future);
    if (!ref.mounted) return;
    // The switch may have been turned off while the model loaded.
    if (ref.read(indexEnabledProvider).value != true) return;

    final indexer = _indexerFor(client, auth.userId, store, embedder);
    state = state.copyWith(phase: IndexPhase.running);
    final before = state.indexed;
    final result = await indexer.run(
      onProgress: (progress) {
        if (!ref.mounted) return;
        state = state.copyWith(
          indexed: before + progress.indexed,
          skipped: progress.skipped,
        );
      },
    );
    if (!ref.mounted) return;
    await _count(client, auth.userId);
    if (!ref.mounted) return;
    if (ref.read(indexEnabledProvider).value != true) return;
    state = state.copyWith(
      skipped: result.skipped,
      phase: result.waiting > 0
          ? IndexPhase.waitingForWifi
          : IndexPhase.upToDate,
    );
  }

  /// Whether backup's "Use Wi-Fi only" is on, as last read.
  bool _wifiOnly = true;

  /// Whether the model and server copies of pictures may be fetched
  /// right now.
  bool _mayDownload() => !_wifiOnly || ref.read(networkControllerProvider);

  Indexer _indexerFor(
    NenapuClient client,
    String userId,
    BackupStore store,
    Embedder embedder,
  ) {
    final key = (client, userId, store, embedder);
    final existing = _indexer;
    // The same session keeps what it has already given up on.
    if (existing != null && _indexerKey == key) return existing;
    _indexerKey = key;
    return _indexer = Indexer(
      client: client,
      ownerId: userId,
      source: DefaultIndexSource(
        client: client,
        backupStore: store,
        library: ref.read(localLibraryProvider),
        mayDownload: _mayDownload,
      ),
      embedder: embedder,
      prepare: ref.read(imagePrepareProvider),
    );
  }

  Future<void> _count(NenapuClient client, String userId) async {
    Future<int> count(String filter) => client.guard(() async {
      final result = await client.pb
          .collection('assets')
          .getList(
            perPage: 1,
            filter: client.pb.filter(filter, {'owner': userId}),
          );
      return result.totalItems;
    });
    final total = await count('owner = {:owner}');
    final indexed = await count('owner = {:owner} && index_state = "done"');
    if (!ref.mounted) return;
    state = state.copyWith(total: total, indexed: indexed);
  }
}
