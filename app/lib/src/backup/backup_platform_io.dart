import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:workmanager/workmanager.dart';

import 'background_backup.dart';
import 'background_scheduler.dart';
import 'backup_store.dart';
import 'workmanager_scheduler.dart';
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

/// Background backup exists on Android only, for now.
BackgroundScheduler createBackgroundScheduler() => Platform.isAndroid
    ? const WorkmanagerScheduler()
    : const NoBackgroundScheduler();

/// Tells Android which function to run for background work. Called once
/// when the app starts.
Future<void> initBackgroundBackup() async {
  if (!Platform.isAndroid) return;
  await Workmanager().initialize(backgroundBackupDispatcher);
}
