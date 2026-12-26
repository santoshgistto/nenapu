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

/// What has been done to complete an item that is on the server, as bits
/// of [BackupItem.looked]. Items from before Nenapu asked for the place
/// have none of them.
abstract final class Looked {
  /// Its date and place were compared with the server's.
  static const details = 1;

  /// So was its file.
  static const file = 2;

  /// The phone kept the place back, so it is worth looking again once it
  /// does not.
  static const placeHidden = 4;

  // What came of it, for the numbers at the end.
  static const completed = 8;
  static const dated = 16;
  static const previewed = 32;
  static const gone = 64;
  static const refused = 128;

  /// The place was sent, so the file has one, and a whole file must differ
  /// from the blanked copy.
  static const placed = 256;

  static const all = details | file;

  /// An item sent with everything that was known.
  static int sent({required bool whole}) => whole ? all : all | placeHidden;
}

/// How far the server's copies have been completed.
class RepairCounts {
  const RepairCounts({
    this.total = 0,
    this.toCheck = 0,
    this.completed = 0,
    this.dated = 0,
    this.previewed = 0,
    this.gone = 0,
    this.refused = 0,
  });

  /// Everything backed up from this phone.
  final int total;

  final int toCheck;
  final int completed;
  final int dated;
  final int previewed;
  final int gone;
  final int refused;

  /// What the server shows differently since.
  int get changes => completed + dated + previewed;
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
    this.looked = 0,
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

  /// See [Looked].
  final int looked;

  /// A copy with some fields changed. Passing null for a nullable field
  /// clears it; leaving it out keeps it.
  BackupItem copyWith({
    Object? sha256 = _keep,
    BackupState? state,
    int? attempts,
    Object? nextAttemptAt = _keep,
    Object? error = _keep,
    Object? remoteId = _keep,
    int? looked,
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
      looked: looked ?? this.looked,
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

  /// The phone's item that was backed up with this SHA-256, or null if
  /// the file did not come from this phone.
  Future<String?> localIdForSha(String sha256);

  /// Gives every failed item a fresh start.
  Future<void> retryFailed();

  /// Returns items left half-done by a crash or a kill to pending.
  Future<void> resetInterrupted();

  /// Backed-up items of which [step], a bit of [Looked], has not been done
  /// and that may be tried at [now].
  Future<List<BackupItem>> toLookAt(
    int step,
    DateTime now, {
    required int limit,
  });

  /// Has the items looked at again whose place the phone kept back.
  Future<void> lookAgainForPlaces();

  /// [placesShown] counts those as still to check.
  Future<RepairCounts> repairCounts({required bool placesShown});

  /// The earliest time after [now] at which a waiting item comes due.
  Future<DateTime?> nextAttemptAfter(DateTime now);

  /// Claims the right to work through the queue, so the app and the
  /// background task never send the same item at the same moment.
  ///
  /// Returns false while another [owner] holds a lock that has not
  /// expired. The holder calls this again to renew it; a lock that is
  /// never released (a crash, a kill) expires after [lockLifetime].
  Future<bool> tryLock(String owner, DateTime now);

  /// Gives the lock up, if [owner] holds it.
  Future<void> unlock(String owner);

  Future<void> close();
}

/// How long a run lock lasts without being renewed.
const lockLifetime = Duration(minutes: 2);

bool _isSettled(BackupState state) =>
    state == BackupState.done || state == BackupState.skipped;

/// A queue held in memory. Used in tests, and where there is no local
/// database.
class MemoryBackupStore implements BackupStore {
  final _items = <String, BackupItem>{};
  String? _lockOwner;
  DateTime? _lockExpires;

  @override
  Future<bool> tryLock(String owner, DateTime now) async {
    final held = _lockOwner != null && _lockExpires!.isAfter(now);
    if (held && _lockOwner != owner) return false;
    _lockOwner = owner;
    _lockExpires = now.add(lockLifetime);
    return true;
  }

  @override
  Future<void> unlock(String owner) async {
    if (_lockOwner == owner) _lockOwner = null;
  }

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
  Future<String?> localIdForSha(String sha256) async {
    for (final item in _items.values) {
      if (item.sha256 == sha256 && _isSettled(item.state)) return item.localId;
    }
    return null;
  }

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

  Iterable<BackupItem> get _onServer => _items.values.where(
    (i) => i.state == BackupState.done && i.sha256 != null,
  );

  @override
  Future<List<BackupItem>> toLookAt(
    int step,
    DateTime now, {
    required int limit,
  }) async => _onServer
      .where(
        (i) =>
            i.looked & step == 0 && !(i.nextAttemptAt?.isAfter(now) ?? false),
      )
      .take(limit)
      .toList();

  @override
  Future<void> lookAgainForPlaces() async {
    for (final item in _onServer.toList()) {
      if (item.looked & Looked.placeHidden == 0) continue;
      _items[item.localId] = item.copyWith(
        looked: item.looked & ~(Looked.all | Looked.placeHidden),
      );
    }
  }

  @override
  Future<RepairCounts> repairCounts({required bool placesShown}) async {
    // Two copies on the phone are one photo on the server.
    int having(int bit) => {
      for (final i in _onServer)
        if (i.looked & bit != 0) i.remoteId ?? i.localId,
    }.length;
    return RepairCounts(
      total: _onServer.length,
      toCheck: _onServer
          .where(
            (i) =>
                i.looked & Looked.all != Looked.all ||
                placesShown && i.looked & Looked.placeHidden != 0,
          )
          .length,
      completed: having(Looked.completed),
      dated: having(Looked.dated),
      previewed: having(Looked.previewed),
      gone: having(Looked.gone),
      refused: having(Looked.refused),
    );
  }

  @override
  Future<DateTime?> nextAttemptAfter(DateTime now) async {
    DateTime? earliest;
    for (final item in _items.values) {
      final at = item.nextAttemptAt;
      if (item.state == BackupState.failed || at == null || !at.isAfter(now)) {
        continue;
      }
      if (earliest == null || at.isBefore(earliest)) earliest = at;
    }
    return earliest;
  }

  @override
  Future<void> close() async {}
}
