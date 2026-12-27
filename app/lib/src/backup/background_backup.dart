import 'dart:async';

import 'package:clock/clock.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;
import 'package:nenapu_media/nenapu_media.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;
import 'package:workmanager/workmanager.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../auth/session_store.dart';
import '../problem/problem_log.dart';
import 'backup_engine.dart';
import 'backup_health.dart';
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

  /// The server did not answer.
  serverAway,

  /// The server has no room left.
  serverFull,

  /// The app and the server do not fit together.
  needsUpdate,

  /// Nothing of what is waiting got through.
  stuck,

  /// The app itself is working through the queue right now.
  busyElsewhere,

  /// It worked through what it could.
  ran;

  /// What stood in the way of a backup, or null if nothing did.
  BackupTrouble? get trouble => switch (this) {
    signedOut => BackupTrouble.signedOut,
    noAccess => BackupTrouble.noAccess,
    waitingForWifi => BackupTrouble.noWifi,
    serverAway => BackupTrouble.serverAway,
    serverFull => BackupTrouble.serverFull,
    needsUpdate => BackupTrouble.needsUpdate,
    stuck => BackupTrouble.stuck,
    turnedOff || busyElsewhere || ran => null,
  };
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

  /// Backs up what it can, and notes how that went for [watchBackup].
  Future<BackgroundOutcome> run() async {
    final outcome = await _run();
    if (outcome != BackgroundOutcome.turnedOff &&
        outcome != BackgroundOutcome.busyElsewhere) {
      await noteBackup(outcome.trouble, clock.now());
    }
    return outcome;
  }

  Future<BackgroundOutcome> _run() async {
    final settings = await loadSettings();
    if (!settings.enabled) return BackgroundOutcome.turnedOff;

    final saved = await session.read();
    final restored = saved == null
        ? null
        : restoreSession(saved, httpClientFactory: httpClientFactory);
    if (saved == null || restored == null) return BackgroundOutcome.signedOut;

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
      try {
        final version = await restored.client.serverVersion();
        if (version.isMisfit) return BackgroundOutcome.needsUpdate;
      } on ClientException {
        return BackgroundOutcome.serverAway;
      }
      // Also tells whether the server is there at all, which an empty
      // queue would not.
      if (!await renewSession(session, saved, restored)) {
        return BackgroundOutcome.serverAway;
      }
      final before = await store.counts();
      await engine.run(budget: budget);
      if (engine.lastRunWasLockedOut) return BackgroundOutcome.busyElsewhere;
      // The engine pauses itself only when the server rejects the session.
      if (engine.isPaused) return BackgroundOutcome.signedOut;
      return switch (engine.serverTrouble) {
        ServerTrouble.away => BackgroundOutcome.serverAway,
        ServerTrouble.full => BackgroundOutcome.serverFull,
        null when isStuck(before, await store.counts()) =>
          BackgroundOutcome.stuck,
        null => BackgroundOutcome.ran,
      };
    } on Unauthorized {
      return BackgroundOutcome.signedOut;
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
      if (task != watchBackupTask) await BackgroundBackup.onDevice().run();
    } on Object catch (error, stack) {
      await noteProblem(error, stack);
      // A failed pass is simply tried again at the next opportunity.
    }
    if (settings != null) {
      try {
        await watchBackup(
          enabled: settings.enabled,
          notifier: platform.createBackupNotifier(),
          now: clock.now(),
        );
      } on Object {
        // Looked at again next time.
      }
    }
    if (task == watchBackupTask) return true;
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
