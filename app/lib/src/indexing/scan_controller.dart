import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nenapu_ai/nenapu_ai.dart'
    show ModelCheckFailed, ModelDownloadFailed;
import 'package:pocketbase/pocketbase.dart' show ClientException;
import 'package:shared_preferences/shared_preferences.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../backup/backup_controller.dart';
import '../backup/backup_settings.dart';
import '../backup/backup_store.dart';
import '../version/server_version.dart';
import 'index_controller.dart' show indexSupportedProvider;
import 'index_source.dart';
import 'pending_photos.dart';

/// A switch in Settings, off until the user turns it on.
abstract class ScanSwitch extends AsyncNotifier<bool> {
  /// The name it is remembered under.
  String get key;

  @override
  Future<bool> build() async =>
      (await SharedPreferences.getInstance()).getBool(key) ?? false;

  Future<void> set(bool enabled) async {
    await (await SharedPreferences.getInstance()).setBool(key, enabled);
    state = AsyncData(enabled);
  }
}

/// Set while something else needs the phone to itself. The scans finish
/// the photo in hand, give their memory back, and wait.
final scansHeldProvider = NotifierProvider<ScansHeld, bool>(ScansHeld.new);

class ScansHeld extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool held) => state = held;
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

  /// Something else is using the phone's processor first.
  waitingForTurn,

  /// The server does not know about this yet.
  serverTooOld,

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

/// What a [PhotoScan] needs to work on the signed-in account.
class ScanSetup {
  const ScanSetup({
    required this.client,
    required this.ownerId,
    required this.source,
    required this.givenUp,
  });

  final NenapuClient client;
  final String ownerId;

  /// The photos that could not be read, remembered from run to run.
  final Set<String> givenUp;

  /// Where pictures come from, given how large a copy is wanted.
  final IndexSource Function(int longEdge) source;
}

/// Decides when a model may go through the photos, and keeps the screen
/// informed.
///
/// It runs while the app is open, when it is turned on and somebody is
/// signed in. Reading photos that are on the phone needs
/// no download; the model and pictures that are only on the server
/// follow backup's Wi-Fi setting.
abstract class ScanController<Model extends Object>
    extends Notifier<IndexStatus> {
  /// Whether the user has turned this on.
  AsyncNotifierProvider<ScanSwitch, bool> get enabledProvider;

  /// Which photos it is about, and which of them are finished, in
  /// PocketBase's filter language.
  String get all;
  String get done;

  Future<bool> downloaded();
  Future<Model> load(void Function(int received, int total) onProgress);
  Future<void> release(Model model);
  PhotoScan scan(ScanSetup setup, Model model);

  /// Asked before the heavy work starts.
  @mustCallSuper
  bool get mayStart => !ref.read(scansHeldProvider);

  /// Whether this is loading its model or working through photos.
  final busy = ValueNotifier(false);

  Model? _model;
  PhotoScan? _scan;

  /// Whose photos [_givenUp] are.
  Object? _session;
  Set<String> _givenUp = {};

  /// How things stood when a run last went through to the end. While they
  /// are the same there is nothing to load the model for.
  ({int total, int indexed, bool mayDownload})? _finished;
  Future<void> _queue = Future.value();

  /// Done when no photo is being worked on.
  Future<void> get idle => _run ?? Future.value();
  Future<void>? _run;

  @override
  IndexStatus build() {
    if (!ref.watch(indexSupportedProvider)) {
      return const IndexStatus(phase: IndexPhase.unsupported);
    }

    ref
      ..listen(enabledProvider, (_, next) {
        // Stop at once; the queued evaluation then settles the state.
        if (next.value == false) _scan?.stop();
        evaluate();
      })
      ..listen(scansHeldProvider, (_, held) {
        if (held) pause();
        evaluate();
      })
      ..listen(misfitProvider, (_, misfit) {
        if (misfit) pause();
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
      _scan?.stop();
      _release().ignore();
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
    final enabled = await ref.read(enabledProvider.future);
    if (!ref.mounted) return;
    if (!enabled) {
      // Turned on again, everything gets another try.
      _session = null;
      state = state.copyWith(phase: IndexPhase.off);
      return;
    }

    if (ref.read(scansHeldProvider)) return;

    final client = ref.read(nenapuClientProvider);
    final auth = ref.read(authControllerProvider);
    if (client == null || auth is! SignedIn) {
      state = state.copyWith(phase: IndexPhase.sessionEnded);
      return;
    }

    if (ref.read(misfitProvider)) {
      state = state.copyWith(phase: IndexPhase.waitingForTurn);
      return;
    }

    try {
      await _count(client, auth.userId);
    } on ClientException catch (e) {
      // It does not understand the question.
      if (e.statusCode != 400) rethrow;
      if (ref.mounted) state = state.copyWith(phase: IndexPhase.serverTooOld);
      return;
    }
    if (!ref.mounted) return;
    if (state.indexed >= state.total) {
      state = state.copyWith(phase: IndexPhase.upToDate);
      return;
    }

    final backup = await ref.read(backupSettingsProvider.future);
    if (!ref.mounted) return;
    _wifiOnly = backup.wifiOnly;

    if (!mayStart) {
      state = state.copyWith(phase: IndexPhase.waitingForTurn);
      return;
    }
    final session = (client, auth.userId);
    if (_session != session) {
      _session = session;
      _givenUp = {};
      _finished = null;
    }
    if (_finished == _standing) {
      // Only what was given up on, or waits for Wi-Fi, is left.
      if (state.phase != IndexPhase.waitingForWifi) {
        state = state.copyWith(phase: IndexPhase.upToDate);
      }
      return;
    }
    busy.value = true;
    try {
      await _work(client, auth.userId);
    } finally {
      // It takes a lot of memory; give it back before somebody else's
      // turn.
      await _release();
      _scan = null;
      if (ref.mounted) busy.value = false;
    }
  }

  ({int total, int indexed, bool mayDownload}) get _standing =>
      (total: state.total, indexed: state.indexed, mayDownload: _mayDownload());

  Future<void> _work(NenapuClient client, String userId) async {
    var model = _model;
    if (model == null) {
      final here = await downloaded();
      if (!ref.mounted) return;
      if (!here && !_mayDownload()) {
        state = state.copyWith(phase: IndexPhase.waitingForWifi);
        return;
      }
      state = state.copyWith(
        phase: here ? IndexPhase.preparing : IndexPhase.downloading,
        received: 0,
      );
      model = await load((received, total) {
        // One update per megabyte is plenty for a progress line.
        if (!ref.mounted || received ~/ 1000000 == state.received ~/ 1000000) {
          return;
        }
        state = state.copyWith(received: received);
      });
      if (!ref.mounted) {
        release(model).ignore();
        return;
      }
      _model = model;
    }

    final store = await ref.read(backupStoreProvider.future);
    if (!ref.mounted) return;
    // The switch may have been turned off while the model loaded.
    if (ref.read(enabledProvider).value != true) return;
    if (!mayStart) {
      state = state.copyWith(phase: IndexPhase.waitingForTurn);
      return;
    }

    final scan = _scan = _scanFor(client, userId, store, model);
    state = state.copyWith(phase: IndexPhase.running);
    final before = state.indexed;
    final run = scan.run(
      onProgress: (progress) {
        if (!ref.mounted) return;
        state = state.copyWith(
          indexed: before + progress.indexed,
          skipped: progress.skipped,
        );
      },
    );
    // However it ends; the error itself is for the caller below.
    _run = run.then((_) {}, onError: (_) {});
    final givenUp = {..._givenUp};
    final IndexProgress result;
    try {
      result = await run;
    } on Object {
      // Something was wrong with more than those photos: they get
      // another try.
      _givenUp = givenUp;
      rethrow;
    } finally {
      _run = null;
    }
    if (!ref.mounted) return;
    await _count(client, userId);
    if (!ref.mounted) return;
    if (ref.read(enabledProvider).value != true) return;
    _finished = mayStart ? _standing : null;
    state = state.copyWith(
      skipped: result.skipped,
      phase: !mayStart
          ? IndexPhase.waitingForTurn
          : result.waiting > 0
          ? IndexPhase.waitingForWifi
          : IndexPhase.upToDate,
    );
  }

  /// Ends the current run once the photo in hand is finished.
  void pause() => _scan?.stop();

  Future<void> _release() async {
    final model = _model;
    _model = null;
    if (model == null) return;
    try {
      await release(model);
    } on Object {
      // Nothing can be done about it, and nothing depends on it.
    }
  }

  /// Whether backup's "Use Wi-Fi only" is on, as last read.
  bool _wifiOnly = true;

  /// Whether the model and server copies of pictures may be fetched
  /// right now.
  bool _mayDownload() => !_wifiOnly || ref.read(networkControllerProvider);

  PhotoScan _scanFor(
    NenapuClient client,
    String userId,
    BackupStore store,
    Model model,
  ) => scan(
    ScanSetup(
      client: client,
      ownerId: userId,
      givenUp: _givenUp,
      source: (longEdge) => DefaultIndexSource(
        client: client,
        backupStore: store,
        library: ref.read(localLibraryProvider),
        mayDownload: _mayDownload,
        longEdge: longEdge,
      ),
    ),
    model,
  );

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
    final total = await count('owner = {:owner} && $all');
    final finished = await count('owner = {:owner} && $all && $done');
    if (!ref.mounted) return;
    state = state.copyWith(total: total, indexed: finished);
  }
}
