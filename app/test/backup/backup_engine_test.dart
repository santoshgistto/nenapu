import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/backup/backup_engine.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/backup/uploader.dart';
import 'package:nenapu_media/nenapu_media.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;

class _Library implements LocalLibrary {
  _Library(this.dir);

  final Directory dir;
  final items_ = <String, LocalItem>{};
  final unavailable = <String>{};

  void add(String id, {AssetKind kind = AssetKind.photo, String? content}) {
    items_[id] = LocalItem(
      localId: id,
      kind: kind,
      takenAt: DateTime.utc(2026, 12, 20, 10),
      takenFrom: TakenFrom.name,
      width: 4000,
      height: 3000,
      duration: kind == AssetKind.video
          ? const Duration(seconds: 12)
          : Duration.zero,
      lat: 12.9,
      lon: 77.5,
      modifiedAt: DateTime.utc(2026, 12, 20, 10),
    );
    File('${dir.path}/$id').writeAsStringSync(content ?? 'bytes of $id');
  }

  final released = <String>[];

  @override
  Future<bool?> locationAllowed() async => whole;

  @override
  Future<bool?> askForLocation() async => true;

  @override
  Future<bool> isGone(String localId) async => false;

  bool whole = true;

  @override
  Future<void> release(File original) async => released.add(original.path);

  @override
  Future<void> releaseAll() async => tidied++;

  int tidied = 0;

  @override
  Future<LocalPermission> permission() async => LocalPermission.granted;

  @override
  Future<Uint8List?> rendition(String localId, {int longEdge = 448}) async =>
      null;

  @override
  Future<LocalPermission> currentPermission() async => LocalPermission.granted;

  @override
  Future<void> openSettings() async {}

  @override
  Stream<LocalItem> items({DateTime? modifiedAfter}) =>
      Stream.fromIterable(items_.values);

  @override
  Future<LocalItem?> item(String localId) async => items_[localId];

  @override
  Future<File> original(String localId) async {
    if (unavailable.contains(localId)) {
      throw const OriginalUnavailable("Couldn't download from iCloud.");
    }
    return File('${dir.path}/$localId');
  }

  @override
  Future<List<int>> preview(
    String localId, {
    int longEdge = 1440,
    int quality = 80,
  }) async => [1, 2, 3];

  @override
  Future<String> savePhoto(
    Uint8List jpeg, {
    required String filename,
    DateTime? takenAt,
  }) => throw UnimplementedError();
}

class _Uploader implements Uploader {
  final jobs = <UploadJob>[];
  final script = <String, List<UploadResult>>{};
  int inFlight = 0;
  int maxInFlight = 0;
  void Function()? onUpload;
  Duration delay = Duration.zero;

  @override
  Future<UploadResult> upload(UploadJob job) async {
    jobs.add(job);
    onUpload?.call();
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    await Future<void>.delayed(delay);
    inFlight--;
    final scripted = script[job.localId];
    if (scripted != null && scripted.isNotEmpty) return scripted.removeAt(0);
    return UploadCreated('remote-${job.localId}');
  }
}

String _sha(String content) => sha256.convert(content.codeUnits).toString();

void main() {
  late Directory dir;
  late _Library library;
  late _Uploader uploader;
  late MemoryBackupStore store;
  late Set<String> onServer;
  late bool sessionExpired;
  late bool serverAway;
  late int asked;
  int? largest;
  late DateTime now;

  BackupEngine engine({bool includeVideos = true}) => BackupEngine(
    store: store,
    library: library,
    uploader: uploader,
    ownerId: 'user1',
    includeVideos: includeVideos,
    now: () => now,
    exists: (sha) async {
      asked++;
      if (serverAway) throw ClientException();
      if (sessionExpired) throw const Unauthorized();
      return ExistsResult(
        exists: onServer.contains(sha),
        id: onServer.contains(sha) ? 'remote-known' : '',
        largest: largest,
      );
    },
  );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('nenapu-engine');
    library = _Library(dir);
    uploader = _Uploader();
    store = MemoryBackupStore();
    onServer = {};
    sessionExpired = false;
    serverAway = false;
    asked = 0;
    largest = null;
    now = DateTime.utc(2026, 12, 22, 12);
  });
  tearDown(() => dir.delete(recursive: true));

  test(
    'scan adds new local items as pending and leaves known ones untouched',
    () async {
      library
        ..add('a')
        ..add('b');
      final e = engine();
      await e.scan();
      await store.update(
        (await store.get('a'))!.copyWith(state: BackupState.done),
      );

      library.add('c');
      await e.scan();

      expect((await store.get('a'))!.state, BackupState.done);
      expect((await store.get('b'))!.state, BackupState.pending);
      expect((await store.get('c'))!.state, BackupState.pending);
    },
  );

  test('scan skips videos when they are turned off', () async {
    library
      ..add('p')
      ..add('v', kind: AssetKind.video);
    await engine(includeVideos: false).scan();

    expect(await store.get('p'), isNotNull);
    expect(await store.get('v'), isNull);
  });

  test(
    'an item the server already has is marked done without uploading',
    () async {
      library.add('a', content: 'same');
      onServer.add(_sha('same'));
      final e = engine();
      await e.scan();
      await e.run();

      final item = (await store.get('a'))!;
      expect(item.state, BackupState.done);
      expect(item.remoteId, 'remote-known');
      expect(item.sha256, _sha('same'));
      expect(uploader.jobs, isEmpty);
    },
  );

  test(
    'a new item is hashed, uploaded with all its details, and marked done',
    () async {
      library.add('v', kind: AssetKind.video, content: 'movie');
      final e = engine();
      await e.scan();
      await e.run();

      final job = uploader.jobs.single;
      expect(job.ownerId, 'user1');
      expect(job.sha256, _sha('movie'));
      expect(job.kind, AssetKind.video);
      expect(job.takenAt, DateTime.utc(2026, 12, 20, 10));
      expect(job.takenFrom, TakenFrom.name);
      expect(job.width, 4000);
      expect(job.height, 3000);
      expect(job.duration, const Duration(seconds: 12));
      expect(job.lat, 12.9);
      expect(job.lon, 77.5);
      expect(job.original.path, endsWith('/v'));
      expect(job.preview, [1, 2, 3]);

      final item = (await store.get('v'))!;
      expect(item.state, BackupState.done);
      expect(item.remoteId, 'remote-v');
    },
  );

  test('copies are deleted after sending, and old ones first', () async {
    library
      ..add('a')
      ..add('b');
    uploader.script['b'] = [const UploadRetryable('network')];
    final e = engine();
    await e.scan();
    await e.run();
    await e.run();
    expect(library.released, unorderedEquals([endsWith('/a'), endsWith('/b')]));
    expect(library.tidied, 1);
  });

  test(
    'a photo that reads differently now is not sent a second time',
    () async {
      library.add('a', content: 'whole');
      onServer.add(_sha('blanked'));
      final e = engine();
      await e.scan();
      // Sent before the phone showed places, but the answer was lost.
      await store.update(
        (await store.get('a'))!.copyWith(sha256: _sha('blanked')),
      );
      await e.run();
      final item = (await store.get('a'))!;
      expect(uploader.jobs, isEmpty);
      expect(item.state, BackupState.done);
      expect(item.remoteId, 'remote-known');
      // Still what the server has.
      expect(item.sha256, _sha('blanked'));
    },
  );

  group('what is known to be complete', () {
    Future<int> looked({bool whole = true, required ExistsResult known}) async {
      library
        ..add('a', content: 'x')
        ..whole = whole;
      final e = BackupEngine(
        store: store,
        library: library,
        uploader: uploader,
        ownerId: 'user1',
        now: () => now,
        exists: (sha) async => known,
      );
      await e.scan();
      await e.run();
      return (await store.get('a'))!.looked;
    }

    test('what is sent now is', () async {
      const none = ExistsResult(exists: false, id: '');
      expect(await looked(known: none), Looked.all);
    });

    test('without the place, only until it is allowed', () async {
      const none = ExistsResult(exists: false, id: '');
      expect(
        await looked(known: none, whole: false),
        Looked.all | Looked.placeHidden,
      );
    });

    test('what was there already is looked at, unless it has been', () async {
      ExistsResult there(TakenFrom? from) => ExistsResult(
        exists: true,
        id: 'r',
        sha256: _sha('x'),
        preview: true,
        takenFrom: from,
      );
      expect(await looked(known: there(null)), 0);
      store = MemoryBackupStore();
      expect(await looked(known: there(TakenFrom.camera)), Looked.all);
    });
  });

  test('a duplicate result counts as done', () async {
    library.add('a');
    uploader.script['a'] = [const UploadDuplicate()];
    final e = engine();
    await e.scan();
    await e.run();
    expect((await store.get('a'))!.state, BackupState.done);
  });

  test(
    'a retryable failure backs off 1, 5, 30 minutes, then 2 hours',
    () async {
      library.add('a');
      uploader.script['a'] = List.filled(
        4,
        const UploadRetryable('network'),
        growable: true,
      );
      final e = engine();
      await e.scan();

      final waits = <Duration>[];
      for (var i = 0; i < 4; i++) {
        await e.run();
        final item = (await store.get('a'))!;
        expect(item.state, BackupState.pending);
        expect(item.attempts, i + 1);
        expect(item.error, 'network');
        waits.add(item.nextAttemptAt!.difference(now));
        now = item.nextAttemptAt!;
      }
      expect(waits, const [
        Duration(minutes: 1),
        Duration(minutes: 5),
        Duration(minutes: 30),
        Duration(hours: 2),
      ]);
    },
  );

  test(
    'a server that is away stops the pass and is held against no item',
    () async {
      for (var i = 0; i < 5; i++) {
        library.add('p$i');
      }
      serverAway = true;
      final e = engine();
      await e.scan();
      // A working day on another network.
      for (var i = 0; i < 100; i++) {
        final before = asked;
        await e.run();
        expect(asked - before, lessThanOrEqualTo(BackupEngine.concurrency));
        expect(e.serverTrouble, ServerTrouble.away);
        now = now.add(const Duration(minutes: 6));
      }
      expect((await store.counts()).failed, 0);

      serverAway = false;
      await e.run();
      expect(e.serverTrouble, isNull);
      expect((await store.counts()).done, 5);
    },
  );

  test('a video there is no room for is not sent, and photos go on', () async {
    library
      ..add('video', content: 'x' * 1000)
      ..add('p1')
      ..add('p2')
      ..add('p3');
    largest = 500;
    var e = engine();
    await e.scan();
    await e.run();
    // So little room is as good as none.
    expect(e.serverTrouble, ServerTrouble.full);
    expect(uploader.jobs.map((j) => j.localId), isNot(contains('video')));

    now = now.add(const Duration(minutes: 31));
    largest = 200 << 20;
    e = engine();
    await e.run();
    expect((await store.counts()).done, 4);
  });

  test('a full server stops the pass until there is room', () async {
    for (var i = 0; i < 5; i++) {
      library.add('p$i');
    }
    for (var i = 0; i < 5; i++) {
      uploader.script['p$i'] = [const UploadServerFull()];
    }
    final e = engine();
    await e.scan();
    await e.run();
    expect(e.serverTrouble, ServerTrouble.full);
    expect(uploader.jobs.length, lessThanOrEqualTo(2));
    expect((await store.counts()).failed, 0);

    uploader.script.clear();
    now = now.add(const Duration(minutes: 31));
    await e.run();
    expect((await store.counts()).done, 5);
  });

  test('an item waiting to retry is not attempted early', () async {
    library.add('a');
    uploader.script['a'] = [const UploadRetryable('network')];
    final e = engine();
    await e.scan();
    await e.run();
    expect(uploader.jobs, hasLength(1));

    now = now.add(const Duration(seconds: 30));
    await e.run();
    expect(uploader.jobs, hasLength(1));

    now = now.add(const Duration(seconds: 31));
    await e.run();
    expect(uploader.jobs, hasLength(2));
    expect((await store.get('a'))!.state, BackupState.done);
  });

  test(
    'an interrupted upload is retried and ends as exactly one success',
    () async {
      library.add('a');
      uploader.script['a'] = [const UploadRetryable('connection lost')];
      final e = engine();
      await e.scan();
      await e.run();
      now = now.add(const Duration(minutes: 1));
      await e.run();

      final item = (await store.get('a'))!;
      expect(item.state, BackupState.done);
      expect(item.error, isNull);
      expect(uploader.jobs, hasLength(2));
      expect(uploader.jobs.map((j) => j.sha256).toSet(), hasLength(1));
    },
  );

  test(
    'after 8 retryable attempts the item is failed with the last reason',
    () async {
      library.add('a');
      uploader.script['a'] = [
        for (var i = 1; i <= 8; i++) UploadRetryable('try $i'),
      ];
      final e = engine();
      await e.scan();
      for (var i = 0; i < 8; i++) {
        await e.run();
        now = now.add(const Duration(hours: 3));
      }

      final item = (await store.get('a'))!;
      expect(item.state, BackupState.failed);
      expect(item.attempts, 8);
      expect(item.error, 'try 8');
      expect(uploader.jobs, hasLength(8));
    },
  );

  test('a rejected upload fails immediately', () async {
    library.add('a');
    uploader.script['a'] = [const UploadRejected('file too large')];
    final e = engine();
    await e.scan();
    await e.run();

    final item = (await store.get('a'))!;
    expect(item.state, BackupState.failed);
    expect(item.error, 'file too large');
  });

  test(
    'an unauthorized upload pauses the engine and keeps the item pending',
    () async {
      library
        ..add('a')
        ..add('b')
        ..add('c');
      uploader.script['a'] = [const UploadUnauthorized()];
      final e = engine();
      await e.scan();
      await e.run();

      expect(e.isPaused, isTrue);
      final a = (await store.get('a'))!;
      expect(a.state, BackupState.pending);
      expect(a.attempts, 0);
      expect((await store.counts()).failed, 0);
    },
  );

  test(
    'an expired session at the server check pauses without failing anything',
    () async {
      library.add('a');
      sessionExpired = true;
      final e = engine();
      await e.scan();
      await e.run();

      expect(e.isPaused, isTrue);
      expect((await store.get('a'))!.state, BackupState.pending);
      expect(uploader.jobs, isEmpty);
    },
  );

  test('resume after signing in again finishes the pending items', () async {
    library
      ..add('a')
      ..add('b');
    sessionExpired = true;
    final e = engine();
    await e.scan();
    await e.run();

    sessionExpired = false;
    e.resume();
    await e.run();

    expect((await store.counts()).done, 2);
  });

  test(
    'an unreadable original is failed with its reason and the queue moves on',
    () async {
      library
        ..add('cloud')
        ..add('local');
      library.unavailable.add('cloud');
      final e = engine();
      await e.scan();
      await e.run();

      final cloud = (await store.get('cloud'))!;
      expect(cloud.state, BackupState.failed);
      expect(cloud.error, "Couldn't download from iCloud.");
      expect((await store.get('local'))!.state, BackupState.done);
    },
  );

  test('an item that has left the phone is skipped', () async {
    library.add('a');
    final e = engine();
    await e.scan();
    library.items_.remove('a');
    await e.run();

    expect((await store.get('a'))!.state, BackupState.skipped);
    expect(uploader.jobs, isEmpty);
  });

  test(
    'a large file is hashed from a stream and matches a one-shot hash',
    () async {
      final big = File('${dir.path}/big');
      final chunk = List<int>.generate(1 << 20, (i) => i % 251);
      final sink = big.openWrite();
      for (var i = 0; i < 8; i++) {
        sink.add(chunk);
      }
      await sink.close();

      final expected = sha256.convert(await big.readAsBytes()).toString();
      expect(await hashFile(big), expected);
    },
  );

  test('progress reports totals and the item being worked on', () async {
    library
      ..add('a')
      ..add('b')
      ..add('c');
    uploader.script['b'] = [const UploadRejected('bad')];
    final e = engine();
    final seen = <BackupProgress>[];
    final sub = e.progress.listen(seen.add);
    await e.scan();
    await e.run();
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    final last = seen.last;
    expect(last.total, 3);
    expect(last.done, 2);
    expect(last.failed, 1);
    expect(last.remaining, 0);
    expect(last.running, isFalse);
    expect(seen.any((p) => p.running && p.current.isNotEmpty), isTrue);
  });

  test('at most two uploads are in flight', () async {
    for (var i = 0; i < 7; i++) {
      library.add('item$i');
    }
    uploader.delay = const Duration(milliseconds: 5);
    final e = engine();
    await e.scan();
    await e.run();

    expect(uploader.maxInFlight, 2);
    expect((await store.counts()).done, 7);
  });

  test('pause stops taking new items; resume continues', () async {
    for (var i = 0; i < 6; i++) {
      library.add('item$i');
    }
    uploader.delay = const Duration(milliseconds: 5);
    final e = engine();
    await e.scan();

    final running = e.run();
    await Future<void>.delayed(const Duration(milliseconds: 2));
    e.pause();
    await running;
    final doneWhilePaused = (await store.counts()).done;
    expect(doneWhilePaused, lessThan(6));
    expect((await store.counts()).failed, 0);

    e.resume();
    await e.run();
    expect((await store.counts()).done, 6);
  });

  test('does nothing while somebody else holds the run lock', () async {
    library.add('a');
    final e = engine();
    await e.scan();
    await store.tryLock('background task', now);

    await e.run();
    expect(uploader.jobs, isEmpty);
    expect(e.lastRunWasLockedOut, isTrue);

    await store.unlock('background task');
    await e.run();
    expect(uploader.jobs, hasLength(1));
    expect(e.lastRunWasLockedOut, isFalse);
  });

  test('releases the run lock when it finishes', () async {
    library.add('a');
    final e = engine();
    await e.scan();
    await e.run();
    expect(await store.tryLock('someone else', now), isTrue);
  });

  test(
    'releases the run lock even when it is paused by an expired session',
    () async {
      library.add('a');
      sessionExpired = true;
      final e = engine();
      await e.scan();
      await e.run();
      expect(await store.tryLock('someone else', now), isTrue);
    },
  );

  test('a time budget stops it taking new items', () async {
    for (var i = 0; i < 6; i++) {
      library.add('item$i');
    }
    final e = engine();
    await e.scan();
    // Every upload "takes" five minutes.
    uploader.onUpload = () => now = now.add(const Duration(minutes: 5));

    await e.run(budget: const Duration(minutes: 9));

    expect(uploader.jobs.length, lessThan(6));
    expect(uploader.jobs, isNotEmpty);
    expect((await store.counts()).failed, 0);
    expect(e.isPaused, isFalse, reason: 'running out of time is not a pause');

    await e.run();
    expect((await store.counts()).done, 6);
  });

  test('calling run twice at once does not double-upload', () async {
    for (var i = 0; i < 4; i++) {
      library.add('item$i');
    }
    uploader.delay = const Duration(milliseconds: 5);
    final e = engine();
    await e.scan();
    await Future.wait([e.run(), e.run()]);

    expect(uploader.jobs, hasLength(4));
  });
}
