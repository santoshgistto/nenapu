import 'dart:async';

import 'package:clock/clock.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nenapu_media/nenapu_media.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../library/timeline_controller.dart';
import 'background_scheduler.dart';
import 'backup_engine.dart';
import 'backup_platform.dart' as platform;
import 'backup_settings.dart';
import 'backup_store.dart';
import 'http_uploader.dart';
import 'uploader.dart';

/// Whether this device can back up its gallery at all.
final backupSupportedProvider = Provider<bool>(
  (ref) => platform.backupSupported,
);

final localLibraryProvider = Provider<LocalLibrary>(
  (ref) => createLocalLibrary(),
);

final backupStoreProvider = FutureProvider<BackupStore>((ref) async {
  final store = await platform.openBackupStore();
  ref.onDispose(store.close);
  return store;
});

/// Arranges backup while the app is closed.
final backgroundSchedulerProvider = Provider<BackgroundScheduler>(
  (ref) => platform.createBackgroundScheduler(),
);

/// Builds the uploader for a signed-in client.
final uploaderFactoryProvider = Provider<Uploader Function(NenapuClient)>(
  (ref) => HttpUploader.new,
);

/// Builds the uploader for an edit, which somebody is waiting for: it
/// gives up when the connection has gone quiet.
final editUploaderFactoryProvider = Provider<Uploader Function(NenapuClient)>(
  (ref) =>
      (client) => HttpUploader(client, stallLimit: const Duration(seconds: 60)),
);

/// Whether the phone is on Wi-Fi (or wired), as opposed to mobile data.
final networkControllerProvider = NotifierProvider<NetworkController, bool>(
  NetworkController.new,
);

class NetworkController extends Notifier<bool> {
  static bool _unmetered(List<ConnectivityResult> results) =>
      results.contains(ConnectivityResult.wifi) ||
      results.contains(ConnectivityResult.ethernet);

  @override
  bool build() {
    final connectivity = Connectivity();
    final subscription = connectivity.onConnectivityChanged.listen(
      (results) => state = _unmetered(results),
    );
    ref.onDispose(subscription.cancel);
    connectivity.checkConnectivity().then((results) {
      if (ref.mounted) state = _unmetered(results);
    }, onError: (_) {});
    // Assume mobile data until told otherwise, so nothing is spent on it.
    return false;
  }
}

enum BackupPhase {
  /// This device cannot back up (a browser).
  unsupported,

  /// The user has not turned backup on.
  off,

  /// The phone will not let the app see its photos.
  needsPermission,

  /// Wi-Fi only is on and the phone is not on Wi-Fi.
  waitingForWifi,

  /// Working through the queue.
  running,

  /// Everything that can be sent has been sent.
  upToDate,

  /// Some items failed for now and will be tried again.
  retrying,

  /// The session is over; backup resumes after signing in.
  sessionEnded,
}

class BackupStatus {
  const BackupStatus({
    required this.phase,
    this.permission,
    this.locationAllowed,
    this.total = 0,
    this.done = 0,
    this.failed = const [],
  });

  final BackupPhase phase;

  /// What the phone lets the app see, once it has been asked.
  final LocalPermission? permission;

  /// Whether it lets the app see where photos were taken; null until that
  /// is known.
  final bool? locationAllowed;

  final int total;
  final int done;

  /// Items given up on, with their reasons.
  final List<BackupItem> failed;

  /// Items on the phone that are not on the server yet.
  int get waiting => total - done - failed.length;

  /// Whether backup is switched on and able to count the gallery.
  bool get isActive =>
      phase != BackupPhase.unsupported &&
      phase != BackupPhase.off &&
      phase != BackupPhase.needsPermission;

  BackupStatus copyWith({
    BackupPhase? phase,
    LocalPermission? permission,
    bool? locationAllowed,
    int? total,
    int? done,
    List<BackupItem>? failed,
  }) {
    return BackupStatus(
      phase: phase ?? this.phase,
      permission: permission ?? this.permission,
      locationAllowed: locationAllowed ?? this.locationAllowed,
      total: total ?? this.total,
      done: done ?? this.done,
      failed: failed ?? this.failed,
    );
  }
}

final backupControllerProvider =
    NotifierProvider<BackupController, BackupStatus>(BackupController.new);

/// Decides when backup may run and keeps the screen informed.
///
/// Backup runs only when it is turned on, somebody is signed in, the
/// phone allows access to its photos, and the network is allowed.
class BackupController extends Notifier<BackupStatus> {
  BackupEngine? _engine;
  Object? _engineKey;
  StreamSubscription<BackupProgress>? _progress;
  Timer? _retryTimer;
  Future<void> _queue = Future.value();

  /// What was last asked of the background scheduler, so it is only
  /// asked again when the answer changes.
  String? _scheduled;

  @override
  BackupStatus build() {
    if (!ref.watch(backupSupportedProvider)) {
      return const BackupStatus(phase: BackupPhase.unsupported);
    }

    ref
      ..listen(backupSettingsProvider, (_, _) => evaluate())
      ..listen(networkControllerProvider, (_, _) => evaluate())
      ..listen(authControllerProvider, (_, _) => evaluate());

    // Coming back to the app is when new photos are most likely.
    final lifecycle = AppLifecycleListener(onResume: evaluate);
    ref.onDispose(() {
      lifecycle.dispose();
      _retryTimer?.cancel();
      _progress?.cancel();
      _engine?.dispose();
    });

    Future.microtask(evaluate);
    return const BackupStatus(phase: BackupPhase.off);
  }

  /// Looks at the current conditions and starts, continues or pauses
  /// the backup accordingly. Calls are run one after another.
  Future<void> evaluate() {
    return _queue = _queue.then((_) async {
      if (!ref.mounted) return;
      try {
        await _evaluate();
      } on Object {
        // A failed pass is retried on the next trigger.
      }
    });
  }

  /// Gives every failed item a fresh start and runs again.
  Future<void> retryFailed() async {
    final store = await ref.read(backupStoreProvider.future);
    await store.retryFailed();
    await evaluate();
  }

  /// Asks to see where photos were taken. Android stops asking after two
  /// refusals; then only its settings help.
  Future<void> allowLocation() async {
    final library = ref.read(localLibraryProvider);
    final asked = clock.stopwatch()..start();
    final allowed = await library.askForLocation();
    // Nobody answers this fast: Android did not ask.
    if (allowed == false && asked.elapsedMilliseconds < 400) {
      await library.openSettings();
    }
    await evaluate();
  }

  /// Opens the phone's settings so photo access can be granted.
  Future<void> openSettings() => ref.read(localLibraryProvider).openSettings();

  Future<void> _evaluate() async {
    _retryTimer?.cancel();
    final settings = await ref.read(backupSettingsProvider.future);
    final store = await ref.read(backupStoreProvider.future);
    if (!ref.mounted) return;
    await _refresh(store);

    final client = ref.read(nenapuClientProvider);
    final auth = ref.read(authControllerProvider);
    final signedIn = client != null && auth is SignedIn;
    await _scheduleBackground(
      settings.enabled && signedIn ? settings.wifiOnly : null,
    );

    if (!settings.enabled) {
      _engine?.pause();
      state = state.copyWith(phase: BackupPhase.off);
      return;
    }

    if (client == null || auth is! SignedIn) {
      _engine?.pause();
      state = state.copyWith(phase: BackupPhase.sessionEnded);
      return;
    }

    final permission = await ref.read(localLibraryProvider).permission();
    if (!ref.mounted) return;
    if (permission == LocalPermission.denied) {
      _engine?.pause();
      state = state.copyWith(
        phase: BackupPhase.needsPermission,
        permission: permission,
      );
      return;
    }

    final location = await ref.read(localLibraryProvider).locationAllowed();
    if (!ref.mounted) return;
    state = state.copyWith(locationAllowed: location);

    // Looking at the gallery needs no network, so it happens first:
    // new photos are counted as waiting even when they cannot be sent.
    final engine = _engineFor(client, auth.userId, settings, store);
    await engine.scan();
    if (!ref.mounted) return;
    await _refresh(store);

    if (settings.wifiOnly && !ref.read(networkControllerProvider)) {
      engine.pause();
      state = state.copyWith(
        phase: BackupPhase.waitingForWifi,
        permission: permission,
      );
      return;
    }

    engine.resume();
    state = state.copyWith(phase: BackupPhase.running, permission: permission);

    final before = state.done;
    await engine.run();
    if (!ref.mounted) return;
    await _refresh(store);

    if (state.done > before) {
      // What was just uploaded should show up in Photos.
      ref.read(timelineControllerProvider.notifier).refresh().ignore();
    }

    state = state.copyWith(
      phase: engine.isPaused
          ? BackupPhase.sessionEnded
          : state.waiting > 0
          ? BackupPhase.retrying
          : BackupPhase.upToDate,
    );

    if (engine.lastRunWasLockedOut && ref.mounted) {
      // The background task is at work; look again shortly.
      _retryTimer = Timer(const Duration(seconds: 20), evaluate);
      return;
    }
    final next = await store.nextAttemptAfter(DateTime.now());
    if (next != null && ref.mounted) {
      _retryTimer = Timer(next.difference(DateTime.now()), evaluate);
    }
  }

  /// Keeps background backup in step: on with the given network rule, or
  /// off when [wifiOnly] is null.
  Future<void> _scheduleBackground(bool? wifiOnly) async {
    final wanted = wifiOnly == null ? 'off' : 'on:$wifiOnly';
    if (_scheduled == wanted) return;
    _scheduled = wanted;
    final scheduler = ref.read(backgroundSchedulerProvider);
    try {
      if (wifiOnly == null) {
        await scheduler.cancel();
      } else {
        await scheduler.schedule(unmeteredOnly: wifiOnly);
      }
    } on Object {
      // Backup still works while the app is open; try again next time.
      _scheduled = null;
    }
  }

  BackupEngine _engineFor(
    NenapuClient client,
    String userId,
    BackupSettings settings,
    BackupStore store,
  ) {
    final key = (client, userId, settings.includeVideos, store);
    final existing = _engine;
    if (existing != null && _engineKey == key) return existing;

    _progress?.cancel();
    existing?.dispose();
    final engine = BackupEngine(
      store: store,
      library: ref.read(localLibraryProvider),
      uploader: ref.read(uploaderFactoryProvider)(client),
      exists: client.exists,
      ownerId: userId,
      includeVideos: settings.includeVideos,
    );
    _progress = engine.progress.listen((progress) {
      if (!ref.mounted) return;
      state = state.copyWith(total: progress.total, done: progress.done);
    });
    _engine = engine;
    _engineKey = key;
    return engine;
  }

  Future<void> _refresh(BackupStore store) async {
    final counts = await store.counts();
    final failed = await store.failed();
    if (!ref.mounted) return;
    state = state.copyWith(
      total: counts.total,
      done: counts.done,
      failed: failed,
    );
  }
}
