import 'dart:io';
import 'dart:typed_data';

import 'package:photo_manager/photo_manager.dart';

import '../library/asset.dart';
import 'local_library.dart';

/// What the app may see, from the gallery plugin's answer.
LocalPermission permissionFromState(PermissionState state) => switch (state) {
  PermissionState.authorized => LocalPermission.granted,
  PermissionState.limited => LocalPermission.limited,
  _ => LocalPermission.denied,
};

/// A gallery entity as the backup sees it. [location] replaces the
/// entity's own, for when it had to be fetched separately.
LocalItem localItemFromEntity(AssetEntity entity, {LatLng? location}) {
  final lat = location?.latitude ?? entity.latitude ?? 0;
  final lon = location?.longitude ?? entity.longitude ?? 0;
  return LocalItem(
    localId: entity.id,
    kind: entity.type == AssetType.video ? AssetKind.video : AssetKind.photo,
    takenAt: entity.createDateSecond == null ? null : entity.createDateTime,
    width: entity.width,
    height: entity.height,
    duration: entity.type == AssetType.video
        ? entity.videoDuration
        : Duration.zero,
    lat: lat,
    lon: lon,
    modifiedAt: entity.modifiedDateTime,
  );
}

/// The pixel size of a preview: the same shape as the original, with
/// its long edge at most [longEdge], and never enlarged.
(int, int) previewSize(int width, int height, int longEdge) {
  if (width <= 0 || height <= 0) return (longEdge, longEdge);
  final long = width > height ? width : height;
  if (long <= longEdge) return (width, height);
  final scale = longEdge / long;
  int scaled(int side) => (side * scale).round().clamp(1, longEdge);
  return (scaled(width), scaled(height));
}

/// The phone's photo gallery, read through the photo_manager plugin.
class PhotoManagerLibrary implements LocalLibrary {
  const PhotoManagerLibrary();

  static const _pageSize = 200;

  @override
  Future<LocalPermission> permission() async =>
      permissionFromState(await PhotoManager.requestPermissionExtend());

  @override
  Future<LocalPermission> currentPermission() async => permissionFromState(
    await PhotoManager.getPermissionState(
      requestOption: const PermissionRequestOption(),
    ),
  );

  @override
  Future<Uint8List?> rendition(String localId, {int longEdge = 448}) async {
    try {
      final entity = await AssetEntity.fromId(localId);
      if (entity == null) return null;
      return await entity.thumbnailDataWithSize(
        ThumbnailSize(longEdge, longEdge),
        quality: 90,
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<void> openSettings() => PhotoManager.openSetting();

  @override
  Stream<LocalItem> items({DateTime? modifiedAfter}) async* {
    final count = await PhotoManager.getAssetCount(type: RequestType.common);
    for (var page = 0; page * _pageSize < count; page++) {
      final entities = await PhotoManager.getAssetListPaged(
        page: page,
        pageCount: _pageSize,
        type: RequestType.common,
      );
      for (final entity in entities) {
        if (entity.type != AssetType.image && entity.type != AssetType.video) {
          continue;
        }
        if (modifiedAfter != null &&
            !entity.modifiedDateTime.isAfter(modifiedAfter)) {
          continue;
        }
        yield localItemFromEntity(entity);
      }
    }
  }

  @override
  Future<LocalItem?> item(String localId) async {
    final entity = await AssetEntity.fromId(localId);
    if (entity == null) return null;
    // Listing often omits the location; ask for it when it matters.
    LatLng? location;
    try {
      location = await entity.latlngAsync();
    } on Object {
      location = null;
    }
    return localItemFromEntity(entity, location: location);
  }

  @override
  Future<File> original(String localId) async {
    final File? file;
    try {
      final entity = await AssetEntity.fromId(localId);
      file = await entity?.originFile;
    } on Object {
      throw const OriginalUnavailable(
        "The original couldn't be read from this phone.",
      );
    }
    if (file == null) {
      throw const OriginalUnavailable(
        "The original isn't on this phone and couldn't be downloaded.",
      );
    }
    return file;
  }

  @override
  Future<List<int>> preview(
    String localId, {
    int longEdge = 1440,
    int quality = 80,
  }) async {
    final entity = await AssetEntity.fromId(localId);
    if (entity == null) return const [];
    final (width, height) = previewSize(entity.width, entity.height, longEdge);
    var bytes = await _thumbnail(entity, ThumbnailSize(width, height), quality);
    // Some videos cannot produce a large frame; a small one still
    // beats no picture at all.
    if (bytes == null || bytes.isEmpty) {
      bytes = await _thumbnail(
        entity,
        const ThumbnailSize.square(512),
        quality,
      );
    }
    return bytes ?? const [];
  }

  static Future<List<int>?> _thumbnail(
    AssetEntity entity,
    ThumbnailSize size,
    int quality,
  ) async {
    try {
      return await entity.thumbnailDataWithSize(
        size,
        format: ThumbnailFormat.jpeg,
        quality: quality,
      );
    } on Object {
      return null;
    }
  }
}
