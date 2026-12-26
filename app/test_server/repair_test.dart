/// The app's own backup and repair against a real Nenapu server.
///
/// Backs up made-up photos and a video the way Android hands them out while
/// the place is kept back, completes them, and compares the server's files
/// with the whole ones, byte for byte. Use an empty account:
///
///     NENAPU_URL=http://127.0.0.1:8090 NENAPU_EMAIL=... NENAPU_PASSWORD=... \
///       flutter test test_server/repair_test.dart
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/backup/backup_engine.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/backup/http_uploader.dart';
import 'package:nenapu/src/backup/repair.dart';
import 'package:nenapu/src/backup/repair_server.dart';
import 'package:nenapu/src/backup/sqlite_backup_store.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:nenapu_media/nenapu_media.dart';

final _added = DateTime.utc(2026, 12, 25, 18);

class _Photo {
  _Photo(this.id, this.whole, this.blanked, {required this.taken, this.from});

  final String id;
  Uint8List whole;
  final Uint8List blanked;
  final DateTime taken;

  /// Where the date comes from, for one without the camera's.
  final TakenFrom? from;

  bool get video => id.startsWith('v');
}

/// A phone's gallery, with Android's way of keeping places back.
class _Phone implements LocalLibrary {
  _Phone(this.dir, this.photos);

  final Directory dir;
  final Map<String, _Photo> photos;
  bool placesShown = false;

  /// As before Nenapu looked where a date comes from.
  bool old = true;
  bool previews = false;

  @override
  Future<LocalItem?> item(String localId) async {
    final photo = photos[localId];
    if (photo == null) return null;
    final dated = photo.from == null;
    return LocalItem(
      localId: localId,
      kind: photo.video ? AssetKind.video : AssetKind.photo,
      takenAt: old && !dated ? _added : photo.taken,
      takenFrom: old ? null : photo.from ?? TakenFrom.camera,
      addedAt: old || dated ? null : _added,
      width: 640,
      height: 480,
      duration: Duration.zero,
      lat: placesShown && dated ? 12.9716 : 0,
      lon: placesShown && dated ? 77.5946 : 0,
      modifiedAt: photo.taken,
    );
  }

  @override
  Stream<LocalItem> items({DateTime? modifiedAfter}) async* {
    for (final id in photos.keys) {
      yield (await item(id))!;
    }
  }

  @override
  Future<File> original(String localId) async {
    final photo = photos[localId]!;
    final mark = placesShown ? '_o' : '';
    return File('${dir.path}/pm_1${mark}_$localId.jpg')
      ..writeAsBytesSync(placesShown ? photo.whole : photo.blanked);
  }

  @override
  Future<bool> isGone(String localId) async => !photos.containsKey(localId);

  @override
  Future<void> release(File original) => original.delete();

  @override
  Future<void> releaseAll() async {}

  @override
  Future<List<int>> preview(
    String localId, {
    int longEdge = 1440,
    int quality = 80,
  }) async => previews
      ? img.encodeJpg(img.Image(width: 64, height: 48))
      : throw StateError('none');

  @override
  Future<bool?> locationAllowed() async => placesShown;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

_Photo _photo(String id, int seed, DateTime taken, {TakenFrom? from}) {
  final random = Random(seed);
  final picture = img.Image(width: 640, height: 480);
  for (final pixel in picture) {
    pixel.setRgb(random.nextInt(256), pixel.x % 256, pixel.y % 256);
  }
  picture.exif.imageIfd['Model'] = 'Pixel 10';
  if (from == null) {
    picture.exif.gpsIfd
      ..[1] = img.IfdValueAscii('N')
      ..[2] = img.IfdValueRational.list([
        img.Rational(12, 1),
        img.Rational(58, 1),
        img.Rational(17, 1),
      ]);
  }
  final whole = img.encodeJpg(picture, quality: 90);
  final blanked = Uint8List.fromList(whole);
  if (from == null) {
    // 12/1 58/1 17/1, as the file keeps them.
    final place = ByteData(24);
    for (final (i, n) in [12, 1, 58, 1, 17, 1].indexed) {
      place.setUint32(i * 4, n, _endian(whole));
    }
    _blank(blanked, place.buffer.asUint8List(), '');
  }
  return _Photo(id, whole, blanked, taken: taken, from: from);
}

Endian _endian(Uint8List jpeg) {
  final at = _find(jpeg, 'Exif\u0000\u0000'.codeUnits) + 6;
  return jpeg[at] == 0x49 ? Endian.little : Endian.big;
}

/// A video large enough to be compared in many pieces.
_Photo _video(String id, DateTime taken) {
  final random = Random(7);
  final whole = Uint8List(12 << 20);
  for (var i = 0; i < whole.length; i++) {
    whole[i] = random.nextInt(256);
  }
  whole.setAll(4, 'ftypisom'.codeUnits);
  final place = 'udta\u0000\u0000\u0000\u001e\u00a9xyz+12.9716+077.5946/';
  // Across the border of two pieces.
  whole.setAll((5 << 20) - 9, place.codeUnits);
  final blanked = Uint8List.fromList(whole);
  _blank(blanked, place.codeUnits, 'free');
  return _Photo(id, whole, blanked, taken: taken);
}

int _find(Uint8List file, List<int> what) {
  for (var i = 0; i <= file.length - what.length; i++) {
    var j = 0;
    while (j < what.length && file[i + j] == what[j]) {
      j++;
    }
    if (j == what.length) return i;
  }
  throw StateError('not in the file');
}

void _blank(Uint8List file, List<int> what, String mark) {
  final at = _find(file, what);
  file
    ..fillRange(at, at + what.length, 0)
    ..setAll(at, mark.codeUnits);
}

void main() {
  final env = Platform.environment;

  test('a blanked backup becomes whole', () async {
    final dir = await Directory.systemTemp.createTemp('nenapu-repair');
    addTearDown(() => dir.delete(recursive: true));
    final client = NenapuClient(env['NENAPU_URL']!);
    final me = await client.pb
        .collection('users')
        .authWithPassword(env['NENAPU_EMAIL']!, env['NENAPU_PASSWORD']!);

    final phone = _Phone(dir, {
      for (final photo in [
        _photo('p1', 1, DateTime.utc(2021, 5, 1, 10)),
        _photo('p2', 2, DateTime.utc(2022, 6, 2, 11)),
        _photo('edited', 3, DateTime.utc(2023, 7, 3, 12)),
        _photo('gone', 4, DateTime.utc(2023, 8, 4, 12)),
        _photo('trashed', 5, DateTime.utc(2023, 9, 5, 12)),
        _photo(
          'whatsapp',
          6,
          DateTime.utc(2019, 3, 19, 12),
          from: TakenFrom.name,
        ),
        _photo('unknown', 8, _added, from: TakenFrom.added),
        _video('v1', DateTime.utc(2024, 1, 6, 9)),
      ])
        photo.id: photo,
    });
    final store = SqliteBackupStore.inMemory();
    BackupEngine engine({required bool repair}) => BackupEngine(
      store: store,
      library: phone,
      uploader: HttpUploader(client),
      exists: client.exists,
      ownerId: me.record.id,
      repair: repair
          ? Repair(
              store: store,
              library: phone,
              server: HttpRepairServer(client),
            )
          : null,
    );

    // What an earlier version of Nenapu did.
    final first = engine(repair: false);
    await first.scan();
    await first.run();
    final ids = <String, String>{};
    for (final id in phone.photos.keys) {
      final item = (await store.get(id))!;
      expect(item.state, BackupState.done, reason: '$id: ${item.error}');
      ids[id] = item.remoteId!;
      await store.update(item.copyWith(looked: 0));
      await client.pb
          .collection('assets')
          .update(ids[id]!, body: {'favorite': id == 'p1'});
    }
    await client.pb.collection('assets').delete(ids['trashed']!);

    // Since then.
    phone
      ..old = false
      ..placesShown = true
      ..previews = true;
    final gone = phone.photos.remove('gone')!;
    final edited = phone.photos['edited']!;
    edited.whole = _photo('edited', 99, edited.taken).whole;

    await engine(repair: true).run();

    final counts = await store.repairCounts(placesShown: true);
    expect(counts.total, 8);
    expect(counts.toCheck, 0);
    expect(counts.completed, 4, reason: 'p1, p2, trashed, v1');
    expect(counts.dated, 1);
    expect(counts.gone, 1);
    expect(counts.refused, 1);
    expect(counts.previewed, 6, reason: 'all but the gone and the edited');

    Future<Asset> stored(String id) async =>
        Asset.fromRecord(await client.pb.collection('assets').getOne(ids[id]!));
    for (final id in ids.keys) {
      final asset = await stored(id);
      final expected = switch (id) {
        'edited' => edited.blanked,
        'gone' => gone.blanked,
        _ => phone.photos[id]!.whole,
      };
      final file = await client.download((t) => client.originalUrl(asset, t));
      expect(file, orderedEquals(expected), reason: id);
      expect(asset.sha256, sha256.convert(file).toString(), reason: id);
      expect((await store.get(id))!.sha256, asset.sha256, reason: id);
      expect(asset.favorite, id == 'p1', reason: id);
    }
    final p1 = await stored('p1');
    expect((p1.lat, p1.lon), (12.9716, 77.5946));
    expect(p1.takenAt, DateTime.utc(2021, 5, 1, 10));
    expect(p1.takenFrom, TakenFrom.camera);
    final whatsapp = await stored('whatsapp');
    expect(whatsapp.takenAt, DateTime.utc(2019, 3, 19, 12));
    expect(whatsapp.takenFrom, TakenFrom.name);
    final unknown = await stored('unknown');
    expect(unknown.takenAt, _added);
    expect(unknown.takenFrom, TakenFrom.added);
    expect((await stored('trashed')).trashedAt, isNotNull);

    // The phone's list is lost, and places are kept back once more: nothing
    // may arrive a second time.
    for (final shown in [true, false]) {
      phone
        ..placesShown = shown
        ..photos.remove('edited');
      final again = SqliteBackupStore.inMemory();
      final e = BackupEngine(
        store: again,
        library: phone,
        uploader: HttpUploader(client),
        exists: client.exists,
        ownerId: me.record.id,
      );
      await e.scan();
      await e.run();
      expect((await again.counts()).done, 6);
      for (final id in phone.photos.keys) {
        expect((await again.get(id))!.remoteId, ids[id], reason: id);
      }
    }
    final all = await client.pb.collection('assets').getFullList();
    expect(all, hasLength(7), reason: '8, and one of them in the trash');
  }, skip: env['NENAPU_URL'] == null ? 'needs a server, see above' : null);
}
