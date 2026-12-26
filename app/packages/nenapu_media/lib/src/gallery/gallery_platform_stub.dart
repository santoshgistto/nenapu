import 'dart:io';
import 'dart:typed_data';

import 'local_library.dart';

/// The photo gallery of the device the app runs on. A browser has none.
LocalLibrary createLocalLibrary() => const _NoLibrary();

class _NoLibrary implements LocalLibrary {
  const _NoLibrary();

  @override
  Future<LocalPermission> permission() async => LocalPermission.denied;

  @override
  Future<LocalPermission> currentPermission() async => LocalPermission.denied;

  @override
  Future<bool?> locationAllowed() async => null;

  @override
  Future<bool?> askForLocation() async => null;

  @override
  Future<void> openSettings() async {}

  @override
  Stream<LocalItem> items({DateTime? modifiedAfter}) => const Stream.empty();

  @override
  Future<LocalItem?> item(String localId) async => null;

  @override
  Future<Uint8List?> rendition(String localId, {int longEdge = 448}) async =>
      null;

  @override
  Future<File> original(String localId) =>
      throw const OriginalUnavailable('Backup is not available here.');

  @override
  Future<bool> isGone(String localId) async => false;

  @override
  Future<void> release(File original) async {}

  @override
  Future<void> releaseAll() async {}

  @override
  Future<List<int>> preview(
    String localId, {
    int longEdge = 1440,
    int quality = 80,
  }) async => const [];

  @override
  Future<String> savePhoto(
    Uint8List jpeg, {
    required String filename,
    DateTime? takenAt,
  }) => throw const GallerySaveFailed();
}
