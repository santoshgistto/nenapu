import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import '../asset_kind.dart';
import '../preview_size.dart';
import 'local_library.dart';
import 'taken.dart';

/// What the app may see, from the gallery plugin's answer.
LocalPermission permissionFromState(PermissionState state) => switch (state) {
  PermissionState.authorized => LocalPermission.granted,
  PermissionState.limited => LocalPermission.limited,
  _ => LocalPermission.denied,
};

/// A gallery entity as the backup sees it. [location] replaces the
/// entity's own, for when it had to be fetched separately. [undated] says
/// that the file has no date of its own; then the entity's is when it
/// reached the phone. Null when that is not known.
LocalItem localItemFromEntity(
  AssetEntity entity, {
  LatLng? location,
  bool? undated,
  String? name,
}) {
  final date = entity.createDateSecond == null ? null : entity.createDateTime;
  final taken = date == null || undated == null
      ? null
      : takenOf(
          camera: undated ? null : date,
          name: name ?? entity.title ?? '',
          modified: entity.modifiedDateTime,
          added: date,
          now: DateTime.now(),
        );
  final lat = location?.latitude ?? entity.latitude ?? 0;
  final lon = location?.longitude ?? entity.longitude ?? 0;
  return LocalItem(
    localId: entity.id,
    kind: entity.type == AssetType.video ? AssetKind.video : AssetKind.photo,
    takenAt: taken?.at ?? date,
    takenFrom: taken?.from,
    addedAt: undated ?? false ? date : null,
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

/// The phone's photo gallery, read through the photo_manager plugin.
class PhotoManagerLibrary implements LocalLibrary {
  const PhotoManagerLibrary();

  static const _pageSize = 200;

  static bool get _android => defaultTargetPlatform == TargetPlatform.android;

  /// The app's own code on Android; not there in background work.
  static const _phone = MethodChannel('nenapu/phone');

  /// The gallery plugin's names for its copies: `pm_ID_NAME`, or
  /// `pm_ID_o_NAME` when Android gave it the file with nothing blanked.
  static final _copy = RegExp(r'^pm_\d+_');
  static final _wholeCopy = RegExp(r'^pm_\d+_o_');

  static const _withLocation = PermissionRequestOption(
    androidPermission: AndroidPermission(
      type: RequestType.common,
      mediaLocation: true,
    ),
  );

  @override
  Future<LocalPermission> permission() async {
    if (!_android) {
      return permissionFromState(await PhotoManager.requestPermissionExtend());
    }
    // Asked for together the first time. Afterwards the place has a
    // question of its own, so that nobody is asked for it unprepared.
    if (await currentPermission() == LocalPermission.denied) {
      await PhotoManager.requestPermissionExtend(requestOption: _withLocation);
    }
    // Refusing only the place must not count as refusing the photos.
    return currentPermission();
  }

  @override
  Future<bool?> locationAllowed() async {
    if (!_android) return true;
    try {
      return await _phone.invokeMethod<bool>('locationAllowed');
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<bool?> askForLocation() async {
    if (_android) {
      await PhotoManager.requestPermissionExtend(requestOption: _withLocation);
    }
    return locationAllowed();
  }

  @override
  bool isWhole(File original) =>
      !_android ||
      _wholeCopy.hasMatch(_nameOf(original)) ||
      // Before Android 10 it is the photo itself, and nothing is blanked.
      !_copy.hasMatch(_nameOf(original));

  @override
  Future<void> release(File original) async {
    if (!_android || !_copy.hasMatch(_nameOf(original))) return;
    try {
      await original.delete();
    } on FileSystemException {
      // Android clears the folder itself when it needs the room.
    }
  }

  @override
  Future<void> releaseAll() async {
    if (_android) await PhotoManager.clearFileCache();
  }

  static String _nameOf(File file) => file.uri.pathSegments.last;

  /// Whether Android found no date in the file. The plugin does not say,
  /// but passes a question on to Android's index.
  static Future<bool?> _undated(String localId) async {
    if (!_android) return false;
    if (int.tryParse(localId) == null) return null;
    try {
      final found = await PhotoManager.getAssetCount(
        filterOption: CustomFilter.sql(
          where: '_id = $localId AND (datetaken IS NULL OR datetaken <= 0)',
        ),
      );
      return found > 0;
    } on Object {
      return null;
    }
  }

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
    final undated = await _undated(localId);
    return localItemFromEntity(
      entity,
      location: location,
      undated: undated,
      name: undated ?? false ? await entity.titleAsync : null,
    );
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

  @override
  Future<String> savePhoto(
    Uint8List jpeg, {
    required String filename,
    DateTime? takenAt,
  }) async {
    try {
      // No latitude or longitude here: iOS refuses to save with them.
      // The place belongs in the file itself.
      final entity = await PhotoManager.editor.saveImage(
        jpeg,
        filename: filename,
        // Android names the file after the title.
        title: filename,
        relativePath: 'Pictures/Nenapu',
        creationDate: takenAt,
      );
      return entity.id;
    } on Object {
      throw const GallerySaveFailed();
    }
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
