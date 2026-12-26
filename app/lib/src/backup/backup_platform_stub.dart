import 'background_scheduler.dart';
import 'backup_health.dart';
import 'backup_store.dart';

/// Whether this device can back up its gallery.
bool get backupSupported => false;

Future<BackupStore> openBackupStore() async => MemoryBackupStore();

BackgroundScheduler createBackgroundScheduler() =>
    const NoBackgroundScheduler();

/// Prepares background work. Nothing to do where there is none.
Future<void> initBackgroundBackup() async {}

BackupNotifier createBackupNotifier() => const NoBackupNotifier();
