/// Where an item is on its way to the server.
enum BackupState {
  /// Waiting its turn, or waiting to be retried.
  pending,

  /// Being fingerprinted.
  hashing,

  /// Being sent.
  uploading,

  /// On the server.
  done,

  /// No longer on the phone, so there is nothing to send.
  skipped,

  /// Given up on, with the reason in [BackupItem.error].
  failed,
}

const _keep = Object();

/// One photo or video in the backup queue.
class BackupItem {
  const BackupItem({
    required this.localId,
    this.sha256,
    this.state = BackupState.pending,
    this.attempts = 0,
    this.nextAttemptAt,
    this.error,
    this.remoteId,
  });

  /// The phone gallery's id for the item.
  final String localId;

  /// The content fingerprint, once computed.
  final String? sha256;

  final BackupState state;

  /// Failed tries so far.
  final int attempts;

  /// Not to be tried again before this time.
  final DateTime? nextAttemptAt;

  /// Why the last try failed.
  final String? error;

  /// The asset's id on the server, once it is there.
  final String? remoteId;

  /// A copy with some fields changed. Passing null for a nullable field
  /// clears it; leaving it out keeps it.
  BackupItem copyWith({
    Object? sha256 = _keep,
    BackupState? state,
    int? attempts,
    Object? nextAttemptAt = _keep,
    Object? error = _keep,
    Object? remoteId = _keep,
  }) {
    return BackupItem(
      localId: localId,
      sha256: identical(sha256, _keep) ? this.sha256 : sha256 as String?,
      state: state ?? this.state,
      attempts: attempts ?? this.attempts,
      nextAttemptAt: identical(nextAttemptAt, _keep)
          ? this.nextAttemptAt
          : nextAttemptAt as DateTime?,
      error: identical(error, _keep) ? this.error : error as String?,
      remoteId: identical(remoteId, _keep)
          ? this.remoteId
          : remoteId as String?,
    );
  }
}

class BackupCounts {
  const BackupCounts({
    required this.total,
    required this.done,
    required this.failed,
  });

  /// Everything in the queue.
  final int total;

  /// On the server, or with nothing left to send.
  final int done;

  final int failed;

  /// Still to be sent.
  int get remaining => total - done - failed;
}

/// The backup queue, kept on the phone so it survives restarts.
abstract class BackupStore {
  /// Adds the ids that are not yet known, as pending. Returns how many
  /// were new.
  Future<int> addPending(Iterable<String> localIds);

  Future<BackupItem?> get(String localId);

  /// Pending items that may be tried at [now], oldest first.
  Future<List<BackupItem>> due(DateTime now, {required int limit});

  Future<void> update(BackupItem item);

  Future<BackupCounts> counts();

  Future<List<BackupItem>> failed();

  /// Gives every failed item a fresh start.
  Future<void> retryFailed();

  /// Returns items left half-done by a crash or a kill to pending.
  Future<void> resetInterrupted();

  /// The earliest time after [now] at which a waiting item comes due.
  Future<DateTime?> nextAttemptAfter(DateTime now);

  Future<void> close();
}

bool _isSettled(BackupState state) =>
    state == BackupState.done || state == BackupState.skipped;

/// A queue held in memory. Used in tests, and where there is no local
/// database.
class MemoryBackupStore implements BackupStore {
  final _items = <String, BackupItem>{};

  @override
  Future<int> addPending(Iterable<String> localIds) async {
    var added = 0;
    for (final id in localIds) {
      if (_items.containsKey(id)) continue;
      _items[id] = BackupItem(localId: id);
      added++;
    }
    return added;
  }

  @override
  Future<BackupItem?> get(String localId) async => _items[localId];

  @override
  Future<List<BackupItem>> due(DateTime now, {required int limit}) async {
    return _items.values
        .where(
          (item) =>
              item.state == BackupState.pending &&
              !(item.nextAttemptAt?.isAfter(now) ?? false),
        )
        .take(limit)
        .toList();
  }

  @override
  Future<void> update(BackupItem item) async => _items[item.localId] = item;

  @override
  Future<BackupCounts> counts() async => BackupCounts(
    total: _items.length,
    done: _items.values.where((i) => _isSettled(i.state)).length,
    failed: _items.values.where((i) => i.state == BackupState.failed).length,
  );

  @override
  Future<List<BackupItem>> failed() async =>
      _items.values.where((i) => i.state == BackupState.failed).toList();

  @override
  Future<void> retryFailed() async {
    for (final item in _items.values.toList()) {
      if (item.state != BackupState.failed) continue;
      _items[item.localId] = item.copyWith(
        state: BackupState.pending,
        attempts: 0,
        error: null,
        nextAttemptAt: null,
      );
    }
  }

  @override
  Future<void> resetInterrupted() async {
    for (final item in _items.values.toList()) {
      if (item.state == BackupState.hashing ||
          item.state == BackupState.uploading) {
        _items[item.localId] = item.copyWith(state: BackupState.pending);
      }
    }
  }

  @override
  Future<DateTime?> nextAttemptAfter(DateTime now) async {
    DateTime? earliest;
    for (final item in _items.values) {
      final at = item.nextAttemptAt;
      if (item.state != BackupState.pending || at == null || !at.isAfter(now)) {
        continue;
      }
      if (earliest == null || at.isBefore(earliest)) earliest = at;
    }
    return earliest;
  }

  @override
  Future<void> close() async {}
}
