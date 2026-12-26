import 'package:workmanager/workmanager.dart';

import 'background_scheduler.dart';

/// The periodic check. Android runs it about every 15 minutes at best.
const periodicBackupTask = 'nenapu.backup.periodic';

/// The check that Android starts when the photo collection changes.
const onNewMediaBackupTask = 'nenapu.backup.onNewMedia';

/// Looks whether backup stands still. It has no conditions, because it is
/// there for when the others cannot run.
const watchBackupTask = 'nenapu.backup.watch';

Constraints _constraints({
  required bool unmeteredOnly,
  bool onNewMedia = false,
}) {
  return Constraints(
    networkType: unmeteredOnly ? NetworkType.unmetered : NetworkType.connected,
    requiresBatteryNotLow: true,
    contentUriTriggers: onNewMedia
        ? [
            ContentUriTrigger(
              uri: 'content://media/external/images/media',
              triggerForDescendants: true,
            ),
            ContentUriTrigger(
              uri: 'content://media/external/video/media',
              triggerForDescendants: true,
            ),
          ]
        : null,
  );
}

/// Registers the task that Android starts when a photo or video is
/// added. It fires once, so the background task registers it again at
/// the end of every run.
Future<void> registerOnNewMedia({required bool unmeteredOnly}) {
  return Workmanager().registerOneOffTask(
    onNewMediaBackupTask,
    onNewMediaBackupTask,
    constraints: _constraints(unmeteredOnly: unmeteredOnly, onNewMedia: true),
    existingWorkPolicy: ExistingWorkPolicy.replace,
  );
}

/// Background backup through Android's WorkManager.
class WorkmanagerScheduler implements BackgroundScheduler {
  const WorkmanagerScheduler();

  @override
  Future<void> schedule({required bool unmeteredOnly}) async {
    await Workmanager().registerPeriodicTask(
      periodicBackupTask,
      periodicBackupTask,
      frequency: const Duration(minutes: 15),
      constraints: _constraints(unmeteredOnly: unmeteredOnly),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
    await registerOnNewMedia(unmeteredOnly: unmeteredOnly);
    await Workmanager().registerPeriodicTask(
      watchBackupTask,
      watchBackupTask,
      frequency: const Duration(hours: 12),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
  }

  @override
  Future<void> cancel() async {
    await Workmanager().cancelByUniqueName(periodicBackupTask);
    await Workmanager().cancelByUniqueName(onNewMediaBackupTask);
    await Workmanager().cancelByUniqueName(watchBackupTask);
  }
}
