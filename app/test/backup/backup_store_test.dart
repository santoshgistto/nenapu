import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/backup/sqlite_backup_store.dart';
import 'package:sqlite3/sqlite3.dart';

/// Every store must behave the same, so the same tests run against each.
void _contract(String name, BackupStore Function() create) {
  group(name, () {
    late BackupStore store;
    final t0 = DateTime.utc(2026, 12, 22, 12);

    setUp(() => store = create());
    tearDown(() => store.close());

    test(
      'addPending adds new items once and leaves known ones alone',
      () async {
        await store.addPending(['a', 'b']);
        final a = (await store.get('a'))!;
        await store.update(a.copyWith(state: BackupState.done, remoteId: 'r1'));

        final added = await store.addPending(['a', 'b', 'c']);

        expect(added, 1);
        expect((await store.get('a'))!.state, BackupState.done);
        expect((await store.get('a'))!.remoteId, 'r1');
        expect((await store.get('c'))!.state, BackupState.pending);
      },
    );

    test('a new item starts pending with no attempts', () async {
      await store.addPending(['a']);
      final item = (await store.get('a'))!;
      expect(item.state, BackupState.pending);
      expect(item.attempts, 0);
      expect(item.sha256, isNull);
      expect(item.nextAttemptAt, isNull);
      expect(item.error, isNull);
      expect(item.remoteId, isNull);
    });

    test('keeps what has been looked at', () async {
      await store.addPending(['a', 'b', 'c', 'd', 'e']);
      Future<void> put(String id, int looked, {BackupState? state}) async =>
          store.update(
            (await store.get(id))!.copyWith(
              state: state ?? BackupState.done,
              sha256: id,
              looked: looked,
            ),
          );
      await put('a', 0);
      await put('b', Looked.details | Looked.dated);
      await put('c', Looked.all | Looked.placeHidden | Looked.refused);
      await put('d', Looked.all | Looked.completed | Looked.previewed);
      await put('e', 0, state: BackupState.failed);

      Future<List<String>> left(int step, {int limit = 9}) async => [
        for (final i in await store.toLookAt(step, t0, limit: limit)) i.localId,
      ];
      expect(await left(Looked.details), ['a']);
      expect(await left(Looked.file), ['a', 'b']);
      expect(await left(Looked.file, limit: 1), ['a']);

      final hidden = await store.repairCounts(placesShown: false);
      expect((hidden.total, hidden.toCheck), (4, 2));
      final shown = await store.repairCounts(placesShown: true);
      expect(shown.toCheck, 3);
      expect(
        (shown.completed, shown.dated, shown.previewed, shown.refused),
        (1, 1, 1, 1),
      );

      await store.lookAgainForPlaces();
      expect(await left(Looked.details), ['a', 'c']);
      // What came of it before still counts.
      expect((await store.get('c'))!.looked, Looked.refused);

      final later = t0.add(const Duration(minutes: 5));
      await store.update(
        (await store.get('a'))!.copyWith(nextAttemptAt: later),
      );
      expect(await left(Looked.details), ['c']);
      expect(await store.nextAttemptAfter(t0), later);
    });

    test('localIdForSha finds a backed-up item by its hash', () async {
      await store.addPending(['a', 'b', 'c']);
      await store.update(
        (await store.get('a'))!.copyWith(sha256: 'h1', state: BackupState.done),
      );
      await store.update(
        (await store.get('b'))!
            .copyWith(sha256: 'h2', state: BackupState.skipped),
      );
      // Hashed but not sent yet: the server cannot hold it from here.
      await store.update((await store.get('c'))!.copyWith(sha256: 'h3'));

      expect(await store.localIdForSha('h1'), 'a');
      expect(await store.localIdForSha('h2'), 'b');
      expect(await store.localIdForSha('h3'), isNull);
      expect(await store.localIdForSha('nope'), isNull);
    });

    test('get returns null for an unknown item', () async {
      expect(await store.get('nope'), isNull);
    });

    test(
      'due returns pending items whose time has come, oldest first',
      () async {
        await store.addPending(['a', 'b', 'c', 'd']);
        await store.update(
          (await store.get('b'))!
              .copyWith(nextAttemptAt: t0.add(const Duration(minutes: 5))),
        );
        await store.update(
          (await store.get('c'))!
              .copyWith(nextAttemptAt: t0.subtract(const Duration(minutes: 1))),
        );
        await store.update(
          (await store.get('d'))!.copyWith(state: BackupState.done),
        );

        final due = await store.due(t0, limit: 10);
        expect(due.map((i) => i.localId), ['a', 'c']);
        expect((await store.due(t0, limit: 1)).map((i) => i.localId), ['a']);
      },
    );

    test('update round-trips every field', () async {
      await store.addPending(['a']);
      final changed = (await store.get('a'))!.copyWith(
        sha256: 'f' * 64,
        state: BackupState.failed,
        attempts: 3,
        nextAttemptAt: t0,
        error: 'no space',
        remoteId: 'r9',
      );
      await store.update(changed);

      final read = (await store.get('a'))!;
      expect(read.sha256, 'f' * 64);
      expect(read.state, BackupState.failed);
      expect(read.attempts, 3);
      expect(read.nextAttemptAt, t0);
      expect(read.error, 'no space');
      expect(read.remoteId, 'r9');
    });

    test('copyWith can clear the error and the retry time', () async {
      await store.addPending(['a']);
      await store.update(
        (await store.get('a'))!.copyWith(error: 'x', nextAttemptAt: t0),
      );
      await store.update(
        (await store.get('a'))!.copyWith(error: null, nextAttemptAt: null),
      );
      final read = (await store.get('a'))!;
      expect(read.error, isNull);
      expect(read.nextAttemptAt, isNull);
    });

    test('counts', () async {
      await store.addPending(['a', 'b', 'c', 'd', 'e']);
      await store.update(
        (await store.get('a'))!.copyWith(state: BackupState.done),
      );
      await store.update(
        (await store.get('b'))!.copyWith(state: BackupState.done),
      );
      await store.update(
        (await store.get('c'))!.copyWith(state: BackupState.failed),
      );
      await store.update(
        (await store.get('d'))!.copyWith(state: BackupState.uploading),
      );

      final counts = await store.counts();
      expect(counts.total, 5);
      expect(counts.done, 2);
      expect(counts.failed, 1);
      expect(counts.remaining, 2);
    });

    test(
      'failed lists failed items; retryFailed makes them pending again',
      () async {
        await store.addPending(['a', 'b']);
        await store.update(
          (await store.get('a'))!
              .copyWith(state: BackupState.failed, attempts: 8, error: 'boom'),
        );

        expect((await store.failed()).map((i) => i.localId), ['a']);

        await store.retryFailed();
        final a = (await store.get('a'))!;
        expect(a.state, BackupState.pending);
        expect(a.attempts, 0);
        expect(a.error, isNull);
        expect(await store.failed(), isEmpty);
      },
    );

    test('resetInterrupted returns half-done items to pending', () async {
      await store.addPending(['a', 'b', 'c']);
      await store.update(
        (await store.get('a'))!.copyWith(state: BackupState.hashing),
      );
      await store.update(
        (await store.get('b'))!.copyWith(state: BackupState.uploading),
      );
      await store.update(
        (await store.get('c'))!.copyWith(state: BackupState.done),
      );

      await store.resetInterrupted();

      expect((await store.get('a'))!.state, BackupState.pending);
      expect((await store.get('b'))!.state, BackupState.pending);
      expect((await store.get('c'))!.state, BackupState.done);
    });

    test('nextAttemptAfter gives the earliest waiting retry', () async {
      await store.addPending(['a', 'b', 'c']);
      expect(await store.nextAttemptAfter(t0), isNull);

      await store.update(
        (await store.get('a'))!
            .copyWith(nextAttemptAt: t0.add(const Duration(minutes: 30))),
      );
      await store.update(
        (await store.get('b'))!
            .copyWith(nextAttemptAt: t0.add(const Duration(minutes: 5))),
      );
      expect(
        await store.nextAttemptAfter(t0),
        t0.add(const Duration(minutes: 5)),
      );
    });

    test('only one owner holds the run lock at a time', () async {
      expect(await store.tryLock('app', t0), isTrue);
      expect(await store.tryLock('background', t0), isFalse);

      await store.unlock('app');
      expect(await store.tryLock('background', t0), isTrue);
    });

    test('the lock holder can renew it', () async {
      expect(await store.tryLock('app', t0), isTrue);
      expect(
        await store.tryLock('app', t0.add(const Duration(seconds: 30))),
        isTrue,
      );
      expect(
        await store.tryLock('background', t0.add(const Duration(minutes: 2))),
        isFalse,
        reason: 'renewed at 30s, so still held at 2 minutes',
      );
    });

    test('a lock that was never released expires', () async {
      expect(await store.tryLock('crashed', t0), isTrue);
      expect(
        await store.tryLock(
          'app',
          t0.add(const Duration(minutes: 1, seconds: 59)),
        ),
        isFalse,
      );
      expect(
        await store.tryLock(
          'app',
          t0.add(const Duration(minutes: 2, seconds: 1)),
        ),
        isTrue,
      );
    });

    test('unlocking somebody else\'s lock does nothing', () async {
      expect(await store.tryLock('app', t0), isTrue);
      await store.unlock('background');
      expect(await store.tryLock('background', t0), isFalse);
    });

    test('handles thousands of items', () async {
      final ids = [for (var i = 0; i < 5000; i++) 'item$i'];
      expect(await store.addPending(ids), 5000);
      expect((await store.counts()).total, 5000);
      expect(await store.due(t0, limit: 50), hasLength(50));
    });
  });
}

void main() {
  _contract('MemoryBackupStore', MemoryBackupStore.new);
  _contract('SqliteBackupStore', SqliteBackupStore.inMemory);

  test('two connections to the same file share the run lock', () async {
    final dir = await Directory.systemTemp.createTemp('nenapu');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/backup.db';
    final app = SqliteBackupStore.open(path);
    final background = SqliteBackupStore.open(path);
    addTearDown(app.close);
    addTearDown(background.close);
    final now = DateTime.utc(2026, 12, 23);

    expect(await app.tryLock('app', now), isTrue);
    expect(await background.tryLock('background', now), isFalse);
    await app.addPending(['a']);
    expect(
      (await background.get('a')),
      isNotNull,
      reason: 'both see the same queue',
    );
    await app.unlock('app');
    expect(await background.tryLock('background', now), isTrue);
  });

  test('a queue from before items were completed is taken over', () async {
    final dir = await Directory.systemTemp.createTemp('nenapu-store');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/backup.db';
    sqlite3.open(path)
      ..execute('''
        CREATE TABLE backup_items (
          local_id        TEXT PRIMARY KEY,
          sha256          TEXT,
          state           TEXT NOT NULL DEFAULT 'pending',
          attempts        INTEGER NOT NULL DEFAULT 0,
          next_attempt_at INTEGER,
          error           TEXT,
          remote_id       TEXT
        )
      ''')
      ..execute(
        "INSERT INTO backup_items VALUES ('a', 'h1', 'done', 7, NULL, NULL, 'r1')",
      )
      ..close();
    for (var i = 0; i < 2; i++) {
      final store = SqliteBackupStore.open(path);
      final item = (await store.get('a'))!;
      expect((item.sha256, item.remoteId), ('h1', 'r1'));
      expect((item.looked, item.attempts), (0, 0));
      await store.close();
    }
  });

  test('SqliteBackupStore keeps its data across reopening', () async {
    final dir = await Directory.systemTemp.createTemp('nenapu');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/backup.db';

    final first = SqliteBackupStore.open(path);
    await first.addPending(['a']);
    await first.update(
      (await first.get('a'))!.copyWith(state: BackupState.done, remoteId: 'r1'),
    );
    await first.close();

    final second = SqliteBackupStore.open(path);
    addTearDown(second.close);
    expect((await second.get('a'))!.remoteId, 'r1');
  });
}
