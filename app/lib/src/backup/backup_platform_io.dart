import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'backup_store.dart';
import 'local_library.dart';
import 'photo_manager_library.dart';
import 'sqlite_backup_store.dart';

/// Whether this device can back up its gallery. Phones only, for now.
bool get backupSupported => Platform.isAndroid || Platform.isIOS;

/// Opens the backup queue kept in the app's private storage.
Future<BackupStore> openBackupStore() async {
  final dir = await getApplicationSupportDirectory();
  return SqliteBackupStore.open(p.join(dir.path, 'backup.db'));
}

LocalLibrary createLocalLibrary() => const PhotoManagerLibrary();
