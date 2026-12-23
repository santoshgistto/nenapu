import 'dart:io';

import 'backup_store.dart';
import 'local_library.dart';

/// Whether this device can back up its gallery.
bool get backupSupported => false;

Future<BackupStore> openBackupStore() async => MemoryBackupStore();

LocalLibrary createLocalLibrary() => const _NoLibrary();

class _NoLibrary implements LocalLibrary {
  const _NoLibrary();

  @override
  Future<LocalPermission> permission() async => LocalPermission.denied;

  @override
  Future<void> openSettings() async {}

  @override
  Stream<LocalItem> items({DateTime? modifiedAfter}) => const Stream.empty();

  @override
  Future<LocalItem?> item(String localId) async => null;

  @override
  Future<File> original(String localId) =>
      throw const OriginalUnavailable('Backup is not available here.');

  @override
  Future<List<int>> preview(
    String localId, {
    int longEdge = 1440,
    int quality = 80,
  }) async => const [];
}
