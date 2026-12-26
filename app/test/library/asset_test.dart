import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:nenapu_media/nenapu_media.dart' show TakenFrom;
import 'package:pocketbase/pocketbase.dart';

import '../fake_server.dart';

void main() {
  test('fromRecord maps every field', () {
    final asset = Asset.fromRecord(
      RecordModel.fromJson(
        FakeServer.assetJson(
          'a1',
          kind: 'video',
          width: 1920,
          height: 1080,
          duration: 12.5,
          lat: 12.97,
          lon: 77.59,
          takenFrom: 'name',
        ),
      ),
    );

    expect(asset.id, 'a1');
    expect(asset.kind, AssetKind.video);
    expect(asset.takenAt, DateTime.utc(2026, 12, 20, 10, 30));
    expect(asset.takenFrom, TakenFrom.name);
    expect(asset.created, DateTime.utc(2026, 12, 21, 8));
    expect(asset.width, 1920);
    expect(asset.height, 1080);
    expect(asset.duration, const Duration(milliseconds: 12500));
    expect(asset.lat, 12.97);
    expect(asset.lon, 77.59);
    expect(asset.hasLocation, isTrue);
    expect(asset.originalFile, 'original_a1.jpg');
    expect(asset.previewFile, 'preview_abc.jpg');
  });

  test('where the date comes from is null when the server does not say', () {
    for (final from in ['', 'moon']) {
      final record = RecordModel.fromJson(
        FakeServer.assetJson('a1', takenFrom: from),
      );
      expect(Asset.fromRecord(record).takenFrom, isNull);
    }
  });

  test('an empty taken_at becomes null and sortDate falls back to created', () {
    final asset = Asset.fromRecord(
      RecordModel.fromJson(FakeServer.assetJson('a1', takenAt: '')),
    );
    expect(asset.takenAt, isNull);
    expect(asset.sortDate, DateTime.utc(2026, 12, 21, 8));
  });

  test('sortDate prefers takenAt', () {
    final asset = Asset.fromRecord(
      RecordModel.fromJson(FakeServer.assetJson('a1')),
    );
    expect(asset.sortDate, DateTime.utc(2026, 12, 20, 10, 30));
  });

  test('coordinates of exactly 0,0 mean "no location"', () {
    final asset = Asset.fromRecord(
      RecordModel.fromJson(FakeServer.assetJson('a1')),
    );
    expect(asset.hasLocation, isFalse);
  });

  test('an unknown kind is treated as a photo', () {
    final asset = Asset.fromRecord(
      RecordModel.fromJson(FakeServer.assetJson('a1', kind: 'hologram')),
    );
    expect(asset.kind, AssetKind.photo);
  });
}
