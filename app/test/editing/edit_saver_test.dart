import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/backup/backup_engine.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/backup/uploader.dart';
import 'package:nenapu/src/editing/edit_saver.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:nenapu_media/nenapu_media.dart' show TakenFrom;
import 'package:pocketbase/pocketbase.dart';

import '../backup/backup_fakes.dart';
import '../fake_server.dart';
import 'pictures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeLibrary library;
  late FakeUploader uploader;
  late Directory workDir;
  late EditSaver saver;
  late MemoryBackupStore phoneStore;
  final edited = jpeg(300, 200);

  Asset original({
    String takenAt = '2024-03-03 10:00:00.000Z',
    String takenFrom = 'name',
  }) => Asset.fromRecord(
    RecordModel.fromJson(
      FakeServer.assetJson(
        'a1',
        takenAt: takenAt,
        takenFrom: takenFrom,
        created: '2024-05-05 09:00:00.000Z',
        lat: 12.9716,
        lon: 77.5946,
      ),
    ),
  );

  setUp(() async {
    library = FakeLibrary();
    uploader = FakeUploader()..answer = (_) => const UploadCreated('new1');
    phoneStore = MemoryBackupStore();
    workDir = await Directory.systemTemp.createTemp('edit-test');
    addTearDown(() => workDir.delete(recursive: true));
    saver = EditSaver(
      uploader: uploader,
      ownerId: 'user1',
      library: library,
      store: phoneStore,
      restore: (id) async {},
      exists: (sha) async => const ExistsResult(exists: true, id: 'known1'),
      workDir: workDir,
      now: () => DateTime(2026, 12, 23, 9, 5, 7),
    );
  });

  Future<EditOutcome> save({
    Asset? asset,
    Uint8List? photo,
    bool toPhone = false,
  }) => saver.save(
    asset: asset ?? original(),
    jpeg: photo ?? edited,
    toPhone: toPhone,
  );

  test('uploads the edit with the date and place of the original', () async {
    final outcome = await save();

    expect((outcome as EditSaved).remoteId, 'new1');
    expect(outcome.phoneCopyFailed, isFalse);
    final job = uploader.jobs.single;
    final file = Uint8List.fromList(uploader.originals.single);
    expect(job.ownerId, 'user1');
    expect(job.kind, AssetKind.photo);
    expect(job.takenAt, DateTime.utc(2024, 3, 3, 10));
    expect(job.takenFrom, TakenFrom.name);
    expect((job.lat, job.lon), (12.9716, 77.5946));
    expect((job.width, job.height), (300, 200));
    expect(job.sha256, sha256.convert(file).toString());
    expect(img.decodeJpg(Uint8List.fromList(job.preview!))!.width, 300);
    expect(job.original.path, endsWith('nenapu_edit_20261223_090507.jpg'));
    final exif = img.decodeJpgExif(file)!;
    expect(exif.exifIfd[0x9003], isNotNull);
    expect(exif.gpsIfd[2], isNotNull);
  });

  test('a date that is only a guess is not written into the file', () async {
    await save(asset: original(takenFrom: 'added'));
    final job = uploader.jobs.single;
    expect(job.takenAt, DateTime.utc(2024, 3, 3, 10));
    expect(job.takenFrom, TakenFrom.added);
    final exif = img.decodeJpgExif(
      Uint8List.fromList(uploader.originals.single),
    )!;
    expect(exif.exifIfd[0x9003], isNull);
  });

  test('a photo with no known date stays beside its original', () async {
    await save(asset: original(takenAt: ''));

    expect(uploader.jobs.single.takenAt, DateTime.utc(2024, 5, 5, 9));
    final exif = img.decodeJpgExif(
      Uint8List.fromList(uploader.originals.single),
    )!;
    expect(
      exif.exifIfd[0x9003],
      isNull,
      reason: 'no date is made up in the file',
    );
  });

  test('the copy on the phone is the very same file', () async {
    await save(toPhone: true);
    expect(library.saved.values.single, uploader.originals.single);
  });

  test("the phone's gallery is left alone unless asked", () async {
    await save();
    expect(library.saved, isEmpty);
  });

  test('saving again after a failed upload adds no second copy', () async {
    uploader.answer = (_) => const UploadRetryable("Couldn't reach it.");
    final first = await save(toPhone: true);
    expect(
      (first as EditNotSaved).message,
      'Saved to this phone, but not to Nenapu. Try again.',
    );

    uploader.answer = (_) => const UploadCreated('new1');
    expect(await save(toPhone: true), isA<EditSaved>());
    expect(library.saved, hasLength(1));
  });

  test(
    'further edits after a failed upload are saved to the phone too',
    () async {
      uploader.answer = (_) => const UploadRetryable("Couldn't reach it.");
      await save(toPhone: true);
      uploader.answer = (_) => const UploadCreated('new1');
      await save(photo: jpeg(300, 200, shade: 10), toPhone: true);
      expect(library.saved, hasLength(2));
    },
  );

  test('a phone that refuses the copy does not stop the upload', () async {
    library.refusesPhotos = true;
    final outcome = await save(toPhone: true);
    expect((outcome as EditSaved).phoneCopyFailed, isTrue);
  });

  test('says what went wrong', () async {
    Future<String> message(UploadResult result) async {
      uploader.answer = (_) => result;
      return (await save() as EditNotSaved).message;
    }

    expect(
      await message(const UploadRetryable('x')),
      "Couldn't save to Nenapu. Your edits are still here. Try again.",
    );
    expect(
      await message(const UploadUnauthorized()),
      'Your session has ended. Sign in again to save to Nenapu.',
    );
    expect(await message(const UploadRejected('Too large.')), 'Too large.');
  });

  test('a file the server already has counts as saved', () async {
    uploader.answer = (_) => const UploadDuplicate();
    final outcome = await save();
    expect((outcome as EditSaved).remoteId, 'known1');
  });

  test('the copy on the phone is known as backed up', () async {
    await save(toPhone: true);
    final item = await phoneStore.get(library.saved.keys.single);
    expect(item!.state, BackupState.done);
    expect(item.remoteId, 'new1');
    expect(item.sha256, uploader.jobs.single.sha256);
  });

  test('deleting an edit from Nenapu does not bring it back', () async {
    await save(toPhone: true);
    final engine = BackupEngine(
      store: phoneStore,
      library: library,
      uploader: uploader,
      ownerId: 'user1',
      // Deleted: the server no longer has it.
      exists: (sha) async => const ExistsResult(exists: false, id: ''),
    );
    await engine.scan();
    await engine.run();
    expect(uploader.jobs, hasLength(1));
  });

  test('a copy that did not reach the server is left for backup', () async {
    uploader.answer = (_) => const UploadRetryable('x');
    await save(toPhone: true);
    expect(await phoneStore.get(library.saved.keys.single), isNull);
  });

  test('leaves no working files behind', () async {
    await save();
    uploader.answer = (_) => const UploadRetryable('x');
    await save();
    expect(workDir.listSync(), isEmpty);
  });

  test(
    'backup finds the copy on the phone and does not send it again',
    () async {
      await save(toPhone: true);
      final sent = uploader.jobs.single.sha256;

      final store = MemoryBackupStore();
      final engine = BackupEngine(
        store: store,
        library: library,
        uploader: uploader,
        ownerId: 'user1',
        exists: (sha) async => ExistsResult(exists: sha == sent, id: 'new1'),
      );
      await engine.scan();
      await engine.run();

      expect(uploader.jobs, hasLength(1));
      final item = await store.get(library.saved.keys.single);
      expect(item!.state, BackupState.done);
      expect(item.remoteId, 'new1');
    },
  );

  group('the same edit is in the trash', () {
    EditSaver saverThat(Future<void> Function(String id) restore) => EditSaver(
      uploader: uploader..answer = (_) => const UploadDuplicate(),
      ownerId: 'user1',
      library: library,
      store: phoneStore,
      restore: restore,
      exists: (sha) async =>
          const ExistsResult(exists: true, id: 'known1', trashed: true),
      workDir: workDir,
    );

    test('it is brought back', () async {
      final restored = <String>[];
      saver = saverThat((id) async => restored.add(id));
      expect((await save() as EditSaved).remoteId, 'known1');
      expect(restored, ['known1']);
    });

    test('it does not claim to be saved when that fails', () async {
      saver = saverThat((id) async => throw StateError('no'));
      expect(await save(), isA<EditNotSaved>());
    });
  });
}
