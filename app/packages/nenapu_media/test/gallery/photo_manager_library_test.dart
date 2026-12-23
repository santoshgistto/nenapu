import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu_media/nenapu_media.dart';
import 'package:nenapu_media/src/gallery/photo_manager_library.dart';
import 'package:nenapu_media/src/preview_size.dart';
import 'package:photo_manager/photo_manager.dart';

void main() {
  test('a photo entity maps to a LocalItem', () {
    final item = localItemFromEntity(
      AssetEntity(
        id: 'abc',
        typeInt: 1,
        width: 4000,
        height: 3000,
        createDateSecond: 1766226600, // 2025-12-20 10:30:00 UTC
        modifiedDateSecond: 1766230200,
        latLng: LatLng(latitude: 12.9716, longitude: 77.5946),
      ),
    );

    expect(item.localId, 'abc');
    expect(item.kind, AssetKind.photo);
    expect(item.takenAt!.toUtc(), DateTime.utc(2025, 12, 20, 10, 30));
    expect(item.width, 4000);
    expect(item.height, 3000);
    expect(item.duration, Duration.zero);
    expect(item.lat, 12.9716);
    expect(item.lon, 77.5946);
    expect(item.modifiedAt.toUtc(), DateTime.utc(2025, 12, 20, 11, 30));
  });

  test('a video entity carries its length', () {
    final item = localItemFromEntity(
      AssetEntity(id: 'v', typeInt: 2, width: 1920, height: 1080, duration: 75),
    );
    expect(item.kind, AssetKind.video);
    expect(item.duration, const Duration(seconds: 75));
  });

  test('an entity with no location or date maps to none', () {
    final item = localItemFromEntity(
      AssetEntity(id: 'x', typeInt: 1, width: 10, height: 10),
    );
    expect(item.lat, 0);
    expect(item.lon, 0);
    expect(item.takenAt, isNull);
  });

  test('an explicit location overrides the entity', () {
    final item = localItemFromEntity(
      AssetEntity(id: 'x', typeInt: 1, width: 10, height: 10),
      location: const LatLng(latitude: 1.5, longitude: 2.5),
    );
    expect(item.lat, 1.5);
    expect(item.lon, 2.5);
  });

  test('preview size keeps the shape with the long edge at the limit', () {
    expect(previewSize(4000, 3000, 1440), (1440, 1080));
    expect(previewSize(3000, 4000, 1440), (1080, 1440));
    expect(previewSize(1000, 1000, 1440), (
      1000,
      1000,
    ), reason: 'never enlarged');
    expect(previewSize(0, 0, 1440), (1440, 1440), reason: 'unknown size');
    expect(previewSize(10000, 100, 1440), (1440, 14));
  });

  test('permission states', () {
    expect(
      permissionFromState(PermissionState.authorized),
      LocalPermission.granted,
    );
    expect(
      permissionFromState(PermissionState.limited),
      LocalPermission.limited,
    );
    expect(permissionFromState(PermissionState.denied), LocalPermission.denied);
    expect(
      permissionFromState(PermissionState.restricted),
      LocalPermission.denied,
    );
    expect(
      permissionFromState(PermissionState.notDetermined),
      LocalPermission.denied,
    );
  });
}
