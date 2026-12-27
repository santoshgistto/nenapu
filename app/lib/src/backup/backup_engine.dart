import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:nenapu_media/nenapu_media.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;

import '../api/nenapu_client.dart';
import 'backup_store.dart';
import 'repair.dart';
import 'uploader.dart';

/// The SHA-256 of [file] as lowercase hex, read as a stream so a large
/// video is never held in memory. Runs off the main thread, so that taps
/// and scrolling stay quick while a backup is going on.
Future<String> hashFile(File file) => compute(_hashPath, file.path);

Future<String> _hashPath(String path) async =>
    (await sha256.bind(File(path).openRead()).first).toString();

/// A snapshot of how the backup is going.
class BackupProgress {
  const BackupProgress({
    required this.total,
    required this.done,
    required this.failed,
    required this.running,
    required this.current,
  });

  final int total;
  final int done;
  final int failed;

  /// Whether the engine is working through the queue right now.
  final bool running;

  /// Gallery ids of the items being worked on.
  final Set<String> current;

  int get remaining => total - done - failed;
}

/// What keeps the server from taking anything at all.
enum ServerTrouble { away, full }

/// Works through the backup queue: fingerprint each item, skip what the
/// server already has, upload the rest, and retry what fails.
class BackupEngine {
  BackupEngine({
    required this.store,
    required this.library,
    required this.uploader,
    required this.exists,
    required this.ownerId,
    this.includeVideos = true,
    this.repair,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// How many items are sent at the same time.
  static const concurrency = 2;

  /// An item is given up on after this many failed tries.
  static const maxAttempts = 8;

  /// How long to wait after the first, second and third failure. Later
  /// failures wait [_laterWait].
  static const _waits = [
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 30),
  ];
  static const _laterWait = Duration(hours: 2);

  /// How long to leave the server alone when it did not answer, or had no
  /// room left.
  static const _awayWait = Duration(minutes: 5);

  /// With less room than this on the server, nothing more is tried.
  static const _roomToGoOn = 100 << 20;
  static const _fullWait = Duration(minutes: 30);

  final BackupStore store;
  final LocalLibrary library;
  final Uploader uploader;

  /// Asks the server whether the account already holds a file.
  final Future<ExistsResult> Function(String sha256) exists;

  final String ownerId;
  final bool includeVideos;

  /// Completes what is on the server already, whenever nothing new is
  /// waiting. Null while the user has not asked for it.
  Repair? repair;
  final DateTime Function() _now;

  /// Identifies this engine as a holder of the queue's run lock.
  final String _owner =
      'engine-${identityHashCode(Object())}-'
      '${DateTime.now().microsecondsSinceEpoch}';

  /// Whether the last [run] did nothing because another engine (the app
  /// or the background task) was already working through the queue.
  bool get lastRunWasLockedOut => _lockedOut;
  bool _lockedOut = false;

  /// What the server could not take in the last [run], which may have ended
  /// early for it. That is
  /// not held against the items: they wait for as long as it takes.
  ServerTrouble? get serverTrouble => _serverTrouble;
  ServerTrouble? _serverTrouble;
  bool _stopped = false;

  final _progress = StreamController<BackupProgress>.broadcast();
  final _current = <String>{};
  Future<void>? _running;
  bool _paused = false;
  bool _tidied = false;
  bool _interrupted = false;

  Stream<BackupProgress> get progress => _progress.stream;

  /// True after [pause], or after the server rejected the session.
  bool get isPaused => _paused;

  /// Stops taking new items. Items already being sent finish.
  void pause() => _paused = true;

  /// Ends a pass that is only completing older items, so that new ones
  /// can be looked for. What is being sent is finished.
  void interruptRepair() => _interrupted = true;

  /// Allows [run] to work again.
  void resume() => _paused = false;

  /// Adds gallery items that are not yet in the queue.
  Future<void> scan() async {
    final batch = <String>[];
    await for (final item in library.items()) {
      if (!includeVideos && item.kind == AssetKind.video) continue;
      batch.add(item.localId);
      if (batch.length >= 500) {
        await store.addPending(batch);
        batch.clear();
      }
    }
    await store.addPending(batch);
    await _emit(running: _running != null);
  }

  /// Works through everything that is due now, then returns. Items
  /// waiting to be retried are left for a later call. Calls that overlap
  /// share one pass.
  ///
  /// With a [budget], no new items are started once that much time has
  /// passed; what is left waits for the next call.
  Future<void> run({Duration? budget}) =>
      _running ??= _run(budget).whenComplete(() => _running = null);

  Future<void> _run(Duration? budget) async {
    _lockedOut = !await store.tryLock(_owner, _now());
    if (_lockedOut) return;
    // Lost when the system froze the app for a while and the other one
    // began in the meantime.
    var lost = false;
    Future<void> keepLock() async {
      if (!await store.tryLock(_owner, _now())) lost = true;
    }

    // One video can take longer than the lock lasts.
    final renewal = Timer.periodic(
      lockLifetime ~/ 4,
      (_) => keepLock().ignore(),
    );
    _interrupted = false;
    _serverTrouble = null;
    _stopped = false;
    try {
      final deadline = budget == null ? null : _now().add(budget);
      if (!_tidied) {
        // Copies left by a pass that was cut off. They would also hide
        // that a photo has changed since.
        _tidied = true;
        await library.releaseAll();
      }
      await store.resetInterrupted();
      var repairing = false;
      while (!_paused && !lost && !_stopped) {
        if (deadline != null && !_now().isBefore(deadline)) break;
        final batch = await store.due(_now(), limit: concurrency);
        if (batch.isNotEmpty) {
          await Future.wait(batch.map(_process));
        } else {
          final repair = this.repair;
          if (repair == null || _interrupted) break;
          try {
            if (!repairing) await repair.begin();
            repairing = true;
            if (!await repair.step()) break;
          } on Unauthorized {
            _paused = true;
            break;
          }
          await _emit(running: true);
        }
        // Still working: keep the lock from expiring.
        await keepLock();
      }
    } finally {
      renewal.cancel();
      await store.unlock(_owner);
    }
    await _emit(running: false);
  }

  Future<void> _process(BackupItem item) async {
    _current.add(item.localId);
    await _emit(running: true);
    try {
      await _backUp(item);
    } on Object catch (error) {
      // Nothing an item does may stop the queue.
      await _retryLater(item, 'Something went wrong: $error');
    } finally {
      _current.remove(item.localId);
      await _emit(running: true);
    }
  }

  Future<void> _backUp(BackupItem queued) async {
    var item = queued;
    final local = await library.item(item.localId);
    if (local == null) {
      await store.update(item.copyWith(state: BackupState.skipped));
      return;
    }

    item = item.copyWith(state: BackupState.hashing);
    await store.update(item);

    final shownBefore = await library.locationAllowed() ?? false;
    final File original;
    try {
      original = await library.original(item.localId);
    } on OriginalUnavailable catch (e) {
      await store.update(
        item.copyWith(state: BackupState.failed, error: e.reason),
      );
      return;
    }

    try {
      await _send(item, local, original, shownBefore);
    } finally {
      await library.release(original);
    }
  }

  Future<void> _send(
    BackupItem queued,
    LocalItem local,
    File original,
    bool shownBefore,
  ) async {
    // Always anew: it may have been read with the place blanked before.
    final sha = await hashFile(original);
    var item = queued.copyWith(sha256: sha);

    final sent = Looked.sent(
      whole: shownBefore && (await library.locationAllowed() ?? false),
    );
    final ExistsResult known;
    try {
      final before = queued.sha256;
      if (before != null && before != sha) {
        // It may have arrived then without the phone hearing of it. A
        // second copy would be worse than one to complete later.
        final earlier = await exists(before);
        if (earlier.exists) {
          await _done(queued, earlier.id, looked: 0);
          return;
        }
      }
      known = await exists(sha);
    } on Unauthorized {
      await _sessionEnded(item);
      return;
    } on ClientException catch (e) {
      if (e.statusCode == 0 || e.statusCode >= 500) {
        await _serverHasTrouble(item, ServerTrouble.away);
      } else {
        await _retryLater(item, 'The server had a problem (${e.statusCode}).');
      }
      return;
    } on Object {
      await _retryLater(item, "Couldn't reach the server.");
      return;
    }
    if (known.exists) {
      // What another phone or an earlier installation has sent is looked
      // at once more, unless that has been done.
      final finished =
          known.sha256 == sha && known.takenFrom != null && known.preview;
      await _done(item, known.id, looked: finished ? sent : 0);
      return;
    }

    final largest = known.largest;
    if (largest != null && await original.length() > largest) {
      // Photos may still fit where a long video does not.
      await _serverHasTrouble(
        item,
        ServerTrouble.full,
        stop: largest < _roomToGoOn,
      );
      return;
    }

    item = item.copyWith(state: BackupState.uploading);
    await store.update(item);

    List<int>? preview;
    try {
      preview = await library.preview(item.localId);
    } on Object {
      // A missing preview is better than a missing backup.
      preview = null;
    }

    final result = await uploader.upload(
      UploadJob(
        localId: item.localId,
        ownerId: ownerId,
        sha256: sha,
        kind: local.kind,
        takenAt: local.takenAt,
        takenFrom: local.takenFrom,
        width: local.width,
        height: local.height,
        duration: local.duration,
        lat: local.lat,
        lon: local.lon,
        original: original,
        preview: preview,
      ),
    );
    switch (result) {
      case UploadCreated(:final remoteId):
        await _done(item, remoteId, looked: sent);
      case UploadDuplicate():
        await _done(item, item.remoteId, looked: 0);
      case UploadUnauthorized():
        await _sessionEnded(item);
      case UploadServerFull():
        await _serverHasTrouble(item, ServerTrouble.full);
      case UploadRetryable(:final reason):
        await _retryLater(item, reason);
      case UploadRejected(:final reason):
        await store.update(
          item.copyWith(state: BackupState.failed, error: reason),
        );
    }
  }

  Future<void> _done(
    BackupItem item,
    String? remoteId, {
    required int looked,
  }) => store.update(
    item.copyWith(
      state: BackupState.done,
      remoteId: remoteId,
      error: null,
      attempts: 0,
      nextAttemptAt: null,
      looked: looked,
    ),
  );

  /// The session is over: stop, and leave the item exactly as waiting.
  Future<void> _sessionEnded(BackupItem item) {
    _paused = true;
    return store.update(item.copyWith(state: BackupState.pending));
  }

  /// The server takes this, or anything, not right now: [stop], and try this one again
  /// after a while.
  Future<void> _serverHasTrouble(
    BackupItem item,
    ServerTrouble trouble, {
    bool stop = true,
  }) {
    _serverTrouble = trouble;
    _stopped = _stopped || stop;
    return store.update(
      item.copyWith(
        state: BackupState.pending,
        nextAttemptAt: _now().add(
          trouble == ServerTrouble.away ? _awayWait : _fullWait,
        ),
      ),
    );
  }

  Future<void> _retryLater(BackupItem item, String reason) {
    final attempts = item.attempts + 1;
    if (attempts >= maxAttempts) {
      return store.update(
        item.copyWith(
          state: BackupState.failed,
          attempts: attempts,
          error: reason,
          nextAttemptAt: null,
        ),
      );
    }
    final wait = attempts <= _waits.length ? _waits[attempts - 1] : _laterWait;
    return store.update(
      item.copyWith(
        state: BackupState.pending,
        attempts: attempts,
        error: reason,
        nextAttemptAt: _now().add(wait),
      ),
    );
  }

  Future<void> _emit({required bool running}) async {
    if (_progress.isClosed) return;
    final counts = await store.counts();
    if (_progress.isClosed) return;
    _progress.add(
      BackupProgress(
        total: counts.total,
        done: counts.done,
        failed: counts.failed,
        running: running,
        current: {..._current},
      ),
    );
  }

  Future<void> dispose() => _progress.close();
}
