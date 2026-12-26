import 'package:sqlite3/sqlite3.dart';

import 'backup_store.dart';

/// The backup queue in a SQLite file on the phone.
///
/// Not available in a browser; import it only from code that runs on a
/// phone or a desktop.
class SqliteBackupStore implements BackupStore {
  SqliteBackupStore._(this._db) {
    // The app and the background task each open this file, so writers
    // must wait for each other instead of failing.
    _db.execute('PRAGMA busy_timeout = 5000');
    _db.execute('PRAGMA journal_mode = WAL');
    _db.execute(
      'CREATE TABLE IF NOT EXISTS backup_lock ('
      'id INTEGER PRIMARY KEY CHECK (id = 1), '
      'owner TEXT NOT NULL, expires_at INTEGER NOT NULL)',
    );
    _db.execute('''
      CREATE TABLE IF NOT EXISTS backup_items (
        local_id        TEXT PRIMARY KEY,
        sha256          TEXT,
        state           TEXT NOT NULL DEFAULT 'pending',
        attempts        INTEGER NOT NULL DEFAULT 0,
        next_attempt_at INTEGER,
        error           TEXT,
        remote_id       TEXT
      )
    ''');
    _addLooked();
    _db.execute(
      'CREATE INDEX IF NOT EXISTS backup_items_state '
      'ON backup_items (state, next_attempt_at)',
    );
    // The search index looks items up by hash, once per photo.
    _db.execute(
      'CREATE INDEX IF NOT EXISTS backup_items_sha256 '
      'ON backup_items (sha256)',
    );
  }

  /// For queues from before [Looked] was kept.
  void _addLooked() {
    // The app and the background task may both get here first.
    _db.execute('BEGIN IMMEDIATE');
    try {
      final columns = _db.select('PRAGMA table_info(backup_items)');
      if (columns.every((c) => c['name'] != 'looked')) {
        _db.execute(
          'ALTER TABLE backup_items '
          'ADD COLUMN looked INTEGER NOT NULL DEFAULT 0',
        );
        // Tries are counted anew for completing them.
        _db.execute(
          "UPDATE backup_items SET attempts = 0 WHERE state = 'done'",
        );
      }
      _db.execute('COMMIT');
    } on Object {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Opens (creating if needed) the queue stored at [path].
  factory SqliteBackupStore.open(String path) =>
      SqliteBackupStore._(sqlite3.open(path));

  /// A queue that lives only as long as the process. For tests.
  factory SqliteBackupStore.inMemory() =>
      SqliteBackupStore._(sqlite3.openInMemory());

  final Database _db;

  static BackupItem _fromRow(Row row) {
    final next = row['next_attempt_at'] as int?;
    return BackupItem(
      localId: row['local_id'] as String,
      sha256: row['sha256'] as String?,
      state: BackupState.values.byName(row['state'] as String),
      attempts: row['attempts'] as int,
      nextAttemptAt: next == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(next, isUtc: true),
      error: row['error'] as String?,
      remoteId: row['remote_id'] as String?,
      looked: row['looked'] as int,
    );
  }

  @override
  Future<int> addPending(Iterable<String> localIds) async {
    final before = _count('1 = 1');
    final insert = _db.prepare(
      'INSERT OR IGNORE INTO backup_items (local_id) VALUES (?)',
    );
    _db.execute('BEGIN');
    try {
      for (final id in localIds) {
        insert.execute([id]);
      }
      _db.execute('COMMIT');
    } on Object {
      _db.execute('ROLLBACK');
      rethrow;
    } finally {
      insert.close();
    }
    return _count('1 = 1') - before;
  }

  @override
  Future<BackupItem?> get(String localId) async {
    final rows = _db.select('SELECT * FROM backup_items WHERE local_id = ?', [
      localId,
    ]);
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  @override
  Future<List<BackupItem>> due(DateTime now, {required int limit}) async {
    final rows = _db.select(
      "SELECT * FROM backup_items WHERE state = 'pending' "
      'AND (next_attempt_at IS NULL OR next_attempt_at <= ?) '
      'ORDER BY rowid LIMIT ?',
      [now.millisecondsSinceEpoch, limit],
    );
    return rows.map(_fromRow).toList();
  }

  @override
  Future<void> update(BackupItem item) async {
    _db.execute(
      'UPDATE backup_items SET sha256 = ?, state = ?, attempts = ?, '
      'next_attempt_at = ?, error = ?, remote_id = ?, looked = ? WHERE local_id = ?',
      [
        item.sha256,
        item.state.name,
        item.attempts,
        item.nextAttemptAt?.millisecondsSinceEpoch,
        item.error,
        item.remoteId,
        item.looked,
        item.localId,
      ],
    );
  }

  int _count(String where) =>
      _db
              .select('SELECT COUNT(*) AS n FROM backup_items WHERE $where')
              .first['n']
          as int;

  @override
  Future<BackupCounts> counts() async => BackupCounts(
    total: _count('1 = 1'),
    done: _count("state IN ('done', 'skipped')"),
    failed: _count("state = 'failed'"),
  );

  @override
  Future<List<BackupItem>> failed() async => _db
      .select(
        "SELECT * FROM backup_items WHERE state = 'failed' ORDER BY rowid",
      )
      .map(_fromRow)
      .toList();

  @override
  Future<String?> localIdForSha(String sha256) async {
    final rows = _db.select(
      'SELECT local_id FROM backup_items '
      "WHERE sha256 = ? AND state IN ('done', 'skipped') LIMIT 1",
      [sha256],
    );
    return rows.isEmpty ? null : rows.first['local_id'] as String;
  }

  @override
  Future<void> retryFailed() async {
    _db.execute(
      "UPDATE backup_items SET state = 'pending', attempts = 0, "
      "error = NULL, next_attempt_at = NULL WHERE state = 'failed'",
    );
  }

  @override
  Future<void> resetInterrupted() async {
    _db.execute(
      "UPDATE backup_items SET state = 'pending' "
      "WHERE state IN ('hashing', 'uploading')",
    );
  }

  static const _onServer = "state = 'done' AND sha256 IS NOT NULL";

  @override
  Future<List<BackupItem>> toLookAt(
    int step,
    DateTime now, {
    required int limit,
  }) async => _db
      .select(
        'SELECT * FROM backup_items WHERE $_onServer AND looked & ? = 0 '
        'AND (next_attempt_at IS NULL OR next_attempt_at <= ?) '
        'ORDER BY rowid LIMIT ?',
        [step, now.millisecondsSinceEpoch, limit],
      )
      .map(_fromRow)
      .toList();

  @override
  Future<void> lookAgainForPlaces() async {
    _db.execute(
      'UPDATE backup_items '
      'SET looked = looked & ~${Looked.all | Looked.placeHidden} '
      'WHERE $_onServer AND looked & ${Looked.placeHidden} != 0',
    );
  }

  @override
  Future<RepairCounts> repairCounts({required bool placesShown}) async {
    final again = placesShown ? 'OR looked & ${Looked.placeHidden} != 0' : '';
    // Two copies on the phone are one photo on the server.
    int having(int bit) =>
        _db
                .select(
                  'SELECT COUNT(DISTINCT COALESCE(remote_id, local_id)) AS n '
                  'FROM backup_items WHERE $_onServer AND looked & $bit != 0',
                )
                .first['n']
            as int;
    return RepairCounts(
      total: _count(_onServer),
      toCheck: _count(
        '$_onServer AND (looked & ${Looked.all} != ${Looked.all} $again)',
      ),
      completed: having(Looked.completed),
      dated: having(Looked.dated),
      previewed: having(Looked.previewed),
      gone: having(Looked.gone),
      refused: having(Looked.refused),
    );
  }

  @override
  Future<DateTime?> nextAttemptAfter(DateTime now) async {
    final value =
        _db.select(
              "SELECT MIN(next_attempt_at) AS at FROM backup_items "
              "WHERE state != 'failed' AND next_attempt_at > ?",
              [now.millisecondsSinceEpoch],
            ).first['at']
            as int?;
    return value == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
  }

  @override
  Future<bool> tryLock(String owner, DateTime now) async {
    // IMMEDIATE takes the write lock up front, so two connections
    // cannot both read "free" and then both claim it.
    _db.execute('BEGIN IMMEDIATE');
    try {
      final rows = _db.select('SELECT owner, expires_at FROM backup_lock');
      final held =
          rows.isNotEmpty &&
          (rows.first['expires_at'] as int) > now.millisecondsSinceEpoch;
      if (held && rows.first['owner'] != owner) {
        _db.execute('ROLLBACK');
        return false;
      }
      _db.execute(
        'INSERT OR REPLACE INTO backup_lock (id, owner, expires_at) '
        'VALUES (1, ?, ?)',
        [owner, now.add(lockLifetime).millisecondsSinceEpoch],
      );
      _db.execute('COMMIT');
      return true;
    } on Object {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  @override
  Future<void> unlock(String owner) async {
    _db.execute('DELETE FROM backup_lock WHERE owner = ?', [owner]);
  }

  @override
  Future<void> close() async => _db.close();
}
