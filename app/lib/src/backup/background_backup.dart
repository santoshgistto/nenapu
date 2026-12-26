import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;
import 'package:nenapu_media/nenapu_media.dart';
import 'package:workmanager/workmanager.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../auth/session_store.dart';
import 'backup_engine.dart';
import 'backup_platform.dart' as platform;
import 'backup_settings.dart';
import 'backup_store.dart';
import 'http_uploader.dart';
import 'repair.dart';
import 'repair_server.dart';
import 'uploader.dart';
import 'workmanager_scheduler.dart';

/// How a background pass ended.
enum BackgroundOutcome {
  /// The user has backup switched off.
  turnedOff,

  /// Nobody is signed in, or the session is no longer accepted.
  signedOut,

  /// The phone does not let the app see its photos.
  noAccess,

  /// Wi-Fi only is on and the phone is on mobile data.
  waitingForWifi,

  /// The app itself is working through the queue right now.
  busyElsewhere,

  /// It worked through what it could.
  ran,
}

/// One pass of backup with no app on screen.
///
/// It builds everything it needs itself, because the background runs in
/// its own isolate with none of the app's state, and it never shows a
/// prompt.
class BackgroundBackup {
  BackgroundBackup({
    required this.loadSettings,
    required this.session,
    required this.library,
    required this.isUnmetered,
    required this.openStore,
    required this.uploaderFor,
    this.repairServerFor = HttpRepairServer.new,
    this.httpClientFactory,
    this.budget = const Duration(minutes: 9),
  });

  /// What runs on a real phone.
  factory BackgroundBackup.onDevice() => BackgroundBackup(
    loadSettings: () => loadBackupSettings(reload: true),
    session: const SecureSessionStore(),
    library: createLocalLibrary(),
    isUnmetered: () async {
      final results = await Connectivity().checkConnectivity();
      return results.contains(ConnectivityResult.wifi) ||
          results.contains(ConnectivityResult.ethernet);
    },
    openStore: platform.openBackupStore,
    uploaderFor: HttpUploader.new,
  );

  final Future<BackupSettings> Function() loadSettings;
  final SessionStore session;
  final LocalLibrary library;
  final Future<bool> Function() isUnmetered;
  final Future<BackupStore> Function() openStore;
  final Uploader Function(NenapuClient) uploaderFor;
  final RepairServer Function(NenapuClient) repairServerFor;
  final http.Client Function()? httpClientFactory;

  /// Android stops background work after ten minutes, so a pass stops
  /// starting new items a little before that.
  final Duration budget;

  Future<BackgroundOutcome> run() async {
    final settings = await loadSettings();
    if (!settings.enabled) return BackgroundOutcome.turnedOff;

    final saved = await session.read();
    final restored = saved == null
        ? null
        : restoreSession(saved, httpClientFactory: httpClientFactory);
    if (restored == null) return BackgroundOutcome.signedOut;

    if (await library.currentPermission() == LocalPermission.denied) {
      return BackgroundOutcome.noAccess;
    }

    final store = await openStore();
    final engine = BackupEngine(
      store: store,
      library: library,
      uploader: uploaderFor(restored.client),
      exists: restored.client.exists,
      ownerId: restored.userId,
      includeVideos: settings.includeVideos,
      repair: settings.completing
          ? Repair(
              store: store,
              library: library,
              server: repairServerFor(restored.client),
            )
          : null,
    );
    try {
      // Counting needs no network, and lets the app show what is waiting.
      await engine.scan();
      if (settings.wifiOnly && !await isUnmetered()) {
        return BackgroundOutcome.waitingForWifi;
      }
      await engine.run(budget: budget);
      if (engine.lastRunWasLockedOut) return BackgroundOutcome.busyElsewhere;
      // The engine pauses itself only when the server rejects the session.
      return engine.isPaused
          ? BackgroundOutcome.signedOut
          : BackgroundOutcome.ran;
    } finally {
      await engine.dispose();
    }
  }
}

/// Where Android enters the app to do background work. It must be a
/// top-level function and must stay in the compiled app.
@pragma('vm:entry-point')
void backgroundBackupDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    BackupSettings? settings;
    try {
      settings = await loadBackupSettings(reload: true);
      await BackgroundBackup.onDevice().run();
    } on Object {
      // A failed pass is simply tried again at the next opportunity.
    }
    // The new-photo trigger fires once; arm it again for next time.
    if (settings != null && settings.enabled) {
      try {
        await registerOnNewMedia(unmeteredOnly: settings.wifiOnly);
      } on Object {
        // The periodic task still covers it.
      }
    }
    return true;
  });
}
