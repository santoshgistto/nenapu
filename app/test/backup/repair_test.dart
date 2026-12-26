import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/backup/backup_engine.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/backup/repair.dart';
import 'package:nenapu/src/backup/repair_server.dart';
import 'package:nenapu/src/backup/sqlite_backup_store.dart';
import 'package:nenapu/src/backup/uploader.dart';
import 'package:nenapu_media/nenapu_media.dart';

import 'backup_fakes.dart';

String _sha(String content) => sha256.convert(content.codeUnits).toString();

final _camera = DateTime.utc(2020, 5, 5, 10);
final _added = DateTime.utc(2026, 12, 25, 18);

LocalItem _local(
  String id, {
  DateTime? takenAt,
  TakenFrom? from = TakenFrom.camera,
  DateTime? addedAt,
  double lat = 12.5,
  double lon = 77.5,
}) => LocalItem(
  localId: id,
  kind: AssetKind.photo,
  takenAt: takenAt ?? _camera,
  takenFrom: from,
  addedAt: addedAt,
  width: 40,
  height: 30,
  duration: Duration.zero,
  lat: lat,
  lon: lon,
  modifiedAt: _camera,
);

ExistsResult _known(
  String id,
  String sha, {
  DateTime? takenAt,
  TakenFrom? takenFrom,
  double lat = 0,
  bool preview = true,
  bool trashed = false,
}) => ExistsResult(
  exists: true,
  id: id,
  sha256: sha,
  takenAt: takenAt ?? _camera,
  takenFrom: takenFrom,
  lat: lat,
  lon: lat,
  preview: preview,
  trashed: trashed,
  knowsDetails: true,
);

void main() {
  late FakeLibrary library;
  late FakeRepairServer server;
  late FakeUploader uploader;
  late BackupStore store;
  late DateTime now;

  setUp(() {
    library = FakeLibrary();
    server = FakeRepairServer();
    uploader = FakeUploader();
    store = SqliteBackupStore.inMemory();
    now = DateTime.utc(2026, 12, 26, 12);
  });
  tearDown(() => store.close());

  /// A photo that was backed up blanked. The phone now gives it whole.
  Future<void> backedUp(
    String id, {
    LocalItem? local,
    ExistsResult? known,
    String? holds,
  }) async {
    library.entries[id] = local ?? _local(id);
    library.held[id] = holds ?? 'whole $id';
    final sha = _sha('blank $id');
    server.photos[sha] = known ?? _known('r-$id', sha);
    await store.addPending([id]);
    await store.update(
      (await store.get(id))!.copyWith(state: BackupState.done, sha256: sha),
    );
  }

  BackupEngine engine() => BackupEngine(
    store: store,
    library: library,
    uploader: uploader,
    exists: (sha) async =>
        const ExistsResult(exists: false, id: '', knowsDetails: true),
    ownerId: 'user1',
    now: () => now,
    repair: Repair(
      store: store,
      library: library,
      server: server,
      now: () => now,
    ),
  );

  Future<RepairCounts> counts() =>
      store.repairCounts(placesShown: library.location ?? false);

  test('sends the place, the date and the whole file', () async {
    final sha = _sha('blank a');
    await backedUp(
      'a',
      local: _local(
        'a',
        takenAt: DateTime.utc(2022, 3, 19, 12),
        from: TakenFrom.name,
        addedAt: _added,
      ),
      known: _known('r-a', sha, takenAt: _added, preview: false),
    );
    await engine().run();

    expect(server.corrections['r-a'], [
      DateTime.utc(2022, 3, 19, 12),
      TakenFrom.name,
      (lat: 12.5, lon: 77.5),
    ]);
    expect(server.sent, {'r-a': 'whole a'});
    expect(server.previews['r-a'], [1, 2, 3]);
    final item = (await store.get('a'))!;
    // Whoever looks for the photo of this phone finds it by its new file.
    expect(item.sha256, _sha('whole a'));
    expect(item.remoteId, 'r-a');
    expect(library.released, hasLength(1));
    final c = await counts();
    expect(
      (c.total, c.toCheck, c.completed, c.dated, c.previewed, c.gone),
      (1, 0, 1, 1, 1, 0),
    );
  });

  test('dates and places of all come before the first file', () async {
    final requests = <String>[];
    server.before = requests.add;
    for (final id in ['a', 'b', 'c', 'd', 'e']) {
      await backedUp(id);
    }
    await engine().run();
    final work = [
      for (final r in requests)
        if (!r.startsWith('look')) r.split(' ').first,
    ];
    expect(work, [...List.filled(5, 'correct'), ...List.filled(5, 'complete')]);
  });

  test('a photo that was whole and right is not sent again', () async {
    final sha = _sha('blank a');
    await backedUp(
      'a',
      local: _local('a', lat: 0, lon: 0),
      holds: 'blank a',
      known: _known('r-a', sha, takenFrom: TakenFrom.camera),
    );
    await engine().run();
    expect(server.corrections, isEmpty);
    expect(server.sent, isEmpty);
    expect(server.previews, isEmpty);
    expect((await counts()).toCheck, 0);
    expect((await counts()).changes, 0);
  });

  test('looks at each once, also after a restart', () async {
    await backedUp('a');
    await engine().run();
    server.before = (r) {
      if (!r.contains('0' * 64)) fail(r);
    };
    await engine().run();
  });

  test('a refusal is counted and not tried again', () async {
    await backedUp('a');
    server.refuses.add('r-a');
    await engine().run();
    final item = (await store.get('a'))!;
    expect(item.sha256, _sha('blank a'));
    expect((await counts()).refused, 1);
    expect((await counts()).toCheck, 0);
  });

  test('gone from the phone, or deleted for good on the server', () async {
    await backedUp('a');
    await backedUp('b');
    library.entries.remove('a');
    server.photos.remove(_sha('blank b'));
    await engine().run();
    expect(server.corrections, isEmpty);
    expect(server.sent, isEmpty);
    final c = await counts();
    expect((c.toCheck, c.gone, c.changes), (0, 1, 0));
  });

  test('a photo in the trash is completed too', () async {
    final sha = _sha('blank a');
    await backedUp('a', known: _known('r-a', sha, trashed: true));
    await engine().run();
    expect(server.sent, {'r-a': 'whole a'});
  });

  test('sent before, with the answer lost', () async {
    await backedUp('a', known: _known('r-a', _sha('whole a')));
    await engine().run();
    expect(server.sent, isEmpty);
    expect((await store.get('a'))!.sha256, _sha('whole a'));
    expect((await counts()).completed, 1);
  });

  group('places kept back', () {
    test('dates are corrected, and the rest once they are allowed', () async {
      library.location = false;
      final sha = _sha('blank a');
      await backedUp(
        'a',
        local: _local(
          'a',
          from: TakenFrom.file,
          addedAt: _added,
          lat: 0,
          lon: 0,
        ),
        holds: 'blank a',
        known: _known('r-a', sha, takenAt: _added),
      );
      await engine().run();
      expect(server.corrections['r-a'], [_camera, TakenFrom.file, null]);
      expect(server.sent, isEmpty);
      expect((await counts()).toCheck, 0);

      library.location = true;
      library.entries['a'] = _local('a', from: TakenFrom.file);
      library.held['a'] = 'whole a';
      server.photos[sha] = _known('r-a', sha, takenFrom: TakenFrom.file);
      expect((await counts()).toCheck, 1);
      await engine().run();
      expect(server.corrections['r-a'], [null, null, (lat: 12.5, lon: 77.5)]);
      expect(server.sent, {'r-a': 'whole a'});
      final c = await counts();
      expect((c.toCheck, c.dated, c.completed), (0, 1, 1));
    });

    test('a photo edited since, still blanked, is left alone', () async {
      library.location = false;
      final sha = _sha('blank a');
      await backedUp(
        'a',
        holds: 'edited and blanked',
        known: _known('r-a', sha, preview: false),
      );
      await engine().run();
      expect(server.sent, isEmpty);
      expect(server.previews, isEmpty);
      expect((await store.get('a'))!.sha256, sha);
    });
  });

  test('an older server is left alone', () async {
    server.knowsDetails = false;
    await backedUp('a');
    await engine().run();
    expect(server.corrections, isEmpty);
    expect((await counts()).toCheck, 1);
  });

  test('new photos go first', () async {
    final order = <String>[];
    server.before = order.add;
    await backedUp('a');
    library.add('new');
    final e = engine();
    await e.scan();
    uploader.answer = (job) {
      order.add('upload');
      return const UploadCreated('r-new');
    };
    await e.run();
    expect(order.first, 'upload');
    expect((await counts()).toCheck, 0);
  });

  test('ends early when asked to, and goes on later', () async {
    for (final id in ['a', 'b', 'c', 'd', 'e', 'f']) {
      await backedUp(id);
    }
    final e = engine();
    server.before = (r) {
      if (r.startsWith('correct')) e.interruptRepair();
    };
    await e.run();
    expect(server.corrections, hasLength(2));
    server.before = null;
    await e.run();
    expect((await counts()).toCheck, 0);
  });

  test(
    'a file that never gets through is tried ever less, then left',
    () async {
      await backedUp('a');
      await backedUp('b');
      var tries = 0;
      server.before = (r) {
        if (r != 'complete r-a') return;
        tries++;
        throw const FileNotSent('reset');
      };
      for (var minute = 0; minute < 24 * 60; minute++) {
        await engine().run();
        now = now.add(const Duration(minutes: 1));
      }
      expect(tries, 8);
      final c = await counts();
      expect((c.toCheck, c.completed, c.refused), (0, 1, 1));
    },
  );

  test('a file is put behind the others before it is sent', () async {
    // Android may end the background work in the middle of a large video.
    await backedUp('a');
    BackupItem? during;
    server.whileSending = () async => during = await store.get('a');
    await engine().run();
    expect(during!.attempts, 1);
    expect(during!.nextAttemptAt!.isAfter(now), isTrue);
    final after = (await store.get('a'))!;
    expect((after.attempts, after.nextAttemptAt), (0, null));
  });

  test('a place without a changed file is looked at again', () async {
    // Allowed a moment ago, and Android still blanks the files.
    await backedUp('a', holds: 'blank a');
    await engine().run();
    expect(server.corrections['r-a']!.last, (lat: 12.5, lon: 77.5));
    expect((await counts()).toCheck, 1);
    library.held['a'] = 'whole a';
    now = now.add(const Duration(minutes: 2));
    await engine().run();
    expect(server.sent, {'r-a': 'whole a'});
  });

  test('photos the app may no longer see are not called gone', () async {
    await backedUp('a');
    library.entries.remove('a');
    library.access = LocalPermission.limited;
    await engine().run();
    expect((await counts()).gone, 0);
    expect((await counts()).toCheck, 1);
  });

  test('unknown whether places are shown counts as hidden', () async {
    library.location = null;
    await backedUp('a', holds: 'blank a', local: _local('a', lat: 0, lon: 0));
    await engine().run();
    expect((await counts()).toCheck, 0);
    library.location = true;
    expect((await counts()).toCheck, 1);
  });

  test('two copies on the phone count as one photo', () async {
    final sha = _sha('blank a');
    await backedUp('a');
    await store.addPending(['copy']);
    library.entries['copy'] = _local('copy');
    library.held['copy'] = 'whole a';
    await store.update(
      (await store.get('copy'))!.copyWith(state: BackupState.done, sha256: sha),
    );
    await engine().run();
    expect((await counts()).completed, 1);
  });

  test('stops when another pass has taken over', () async {
    for (final id in ['a', 'b', 'c', 'd']) {
      await backedUp(id);
    }
    server.before = (r) {
      if (!r.startsWith('correct')) return;
      store.tryLock('x', now.add(const Duration(hours: 1))).ignore();
    };
    await engine().run();
    expect(server.corrections, hasLength(2));
  });

  test('a camera date found in the file replaces the day it arrived', () {
    final local = _local('a', addedAt: _added);
    expect(betterDate(local, _known('r', '', takenAt: _added)), (
      at: _camera,
      from: TakenFrom.camera,
    ));
  });

  test('a server that is away stops it and costs nothing', () async {
    for (final id in ['a', 'b', 'c', 'd', 'e', 'f']) {
      await backedUp(id);
    }
    var requests = 0;
    server.before = (r) {
      if (r.contains('0' * 64)) return;
      requests++;
      throw const ServerAway();
    };
    for (var pass = 0; pass < 12; pass++) {
      requests = 0;
      await engine().run();
      expect(requests, lessThanOrEqualTo(4));
      now = now.add(const Duration(hours: 3));
    }
    expect((await counts()).refused, 0);
    expect(await store.nextAttemptAfter(DateTime.utc(2026)), isNotNull);

    server.before = null;
    await engine().run();
    expect((await counts()).completed, 6);
  });

  test('one photo the server fails on does not hold up the others', () async {
    await backedUp('a');
    await backedUp('b');
    await backedUp('c');
    server.before = (r) {
      if (r == 'complete r-a') throw StateError('500');
    };
    for (var pass = 0; pass < 10; pass++) {
      await engine().run();
      now = now.add(const Duration(hours: 3));
    }
    final c = await counts();
    expect((c.toCheck, c.completed, c.refused), (0, 2, 1));
  });

  test('the end of the session stops it', () async {
    await backedUp('a');
    server.before = (r) {
      if (r.startsWith('correct')) throw const Unauthorized();
    };
    final e = engine();
    await e.run();
    expect(e.isPaused, isTrue);
    expect((await counts()).toCheck, 1);
  });

  group('which date is better', () {
    final name = DateTime.utc(2022, 3, 19, 12);

    test('an uncertain one never replaces the camera\'s', () {
      // The file has lost its date since: another app saved it.
      for (final from in [TakenFrom.name, TakenFrom.file, TakenFrom.added]) {
        final local = _local(
          'a',
          takenAt: _camera.add(const Duration(hours: 3)),
          from: from,
          addedAt: _added,
        );
        expect(betterDate(local, _known('r', '')), isNull, reason: '$from');
      }
    });

    test('a name replaces the day it reached another phone', () {
      final local = _local(
        'a',
        takenAt: name,
        from: TakenFrom.name,
        addedAt: _added,
      );
      final other = _known('r', '', takenAt: DateTime.utc(2024, 1, 1));
      expect(betterDate(local, other), (at: name, from: TakenFrom.name));
    });

    test('a surer one replaces a less sure one, and never the reverse', () {
      final local = _local(
        'a',
        takenAt: name,
        from: TakenFrom.name,
        addedAt: _added,
      );
      for (final (from, better) in [
        (TakenFrom.camera, false),
        (TakenFrom.name, false),
        (TakenFrom.file, true),
        (TakenFrom.added, true),
      ]) {
        final known = _known('r', '', takenFrom: from);
        expect(betterDate(local, known) != null, better, reason: '$from');
      }
    });

    test('the right one is only marked', () {
      expect(betterDate(_local('a'), _known('r', '')), (
        at: null,
        from: TakenFrom.camera,
      ));
      final added = _local(
        'a',
        takenAt: _added,
        from: TakenFrom.added,
        addedAt: _added,
      );
      expect(betterDate(added, _known('r', '', takenAt: _added)), (
        at: null,
        from: TakenFrom.added,
      ));
    });

    test('nothing is said when the phone does not know', () {
      expect(betterDate(_local('a', from: null), _known('r', '')), isNull);
    });
  });
}
