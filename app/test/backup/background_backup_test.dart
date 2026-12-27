import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/auth/session_store.dart';
import 'package:nenapu/src/backup/background_backup.dart';
import 'package:nenapu/src/backup/backup_controller.dart';
import 'package:nenapu/src/backup/backup_health.dart';
import 'package:nenapu/src/backup/backup_settings.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/backup/uploader.dart';
import 'package:nenapu/src/version/version.dart';
import 'package:nenapu_media/nenapu_media.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_server.dart';
import '../signed_in.dart';
import 'backup_fakes.dart';
import 'backup_screen_test.dart' show settle;

void main() {
  late FakeLibrary library;
  late FakeUploader uploader;
  late MemoryBackupStore store;
  late FakeServer server;
  late MemorySessionStore session;
  var unmetered = true;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    library = FakeLibrary()..add('a');
    uploader = FakeUploader();
    store = MemoryBackupStore();
    server = FakeServer();
    unmetered = true;
    session = MemorySessionStore()
      ..value = jsonEncode({
        'serverUrl': 'https://photos.example.com',
        'token': FakeServer.token,
        'record': {'id': FakeServer.userId, 'collectionName': 'users'},
      });
  });

  BackgroundBackup task({
    BackupSettings settings = const BackupSettings(enabled: true),
    Duration budget = const Duration(minutes: 9),
    FakeRepairServer? repair,
    void Function()? beforeStore,
  }) => BackgroundBackup(
    loadSettings: () async => settings,
    session: session,
    library: library,
    isUnmetered: () async => unmetered,
    openStore: () async {
      beforeStore?.call();
      return store;
    },
    uploaderFor: (client) => uploader,
    repairServerFor: (client) => repair ?? FakeRepairServer(),
    httpClientFactory: server.client,
    budget: budget,
  );

  test('backs up new photos', () async {
    expect(await task().run(), BackgroundOutcome.ran);
    expect(uploader.uploaded, ['a']);
    expect((await store.counts()).done, 1);
  });

  test('completes earlier ones, once that was started', () async {
    await store.addPending(['a']);
    await store.update(
      (await store.get('a'))!
          .copyWith(state: BackupState.done, sha256: 'a' * 64),
    );
    final repair = FakeRepairServer();
    repair.photos['a' * 64] = ExistsResult(
      exists: true,
      id: 'r-a',
      sha256: 'a' * 64,
      knowsDetails: true,
    );
    // The app's own code is not there to ask.
    library.location = null;

    await task(repair: repair).run();
    expect(repair.corrections, isEmpty);

    const started = BackupSettings(enabled: true, completing: true);
    await task(settings: started, repair: repair).run();
    expect(repair.corrections.keys, ['r-a']);
    expect(library.locationRequests, 0);
    // Not known to be whole, so the app looks again.
    expect((await store.get('a'))!.looked & Looked.placeHidden, isNot(0));
  });

  test('does nothing when backup is turned off', () async {
    expect(
      await task(settings: const BackupSettings()).run(),
      BackgroundOutcome.turnedOff,
    );
    expect(uploader.uploaded, isEmpty);
    expect((await store.counts()).total, 0);
  });

  test('does nothing when nobody is signed in', () async {
    session.value = null;
    expect(await task().run(), BackgroundOutcome.signedOut);
    expect(uploader.uploaded, isEmpty);
  });

  test('unreadable saved session counts as signed out', () async {
    session.value = 'not json';
    expect(await task().run(), BackgroundOutcome.signedOut);
  });

  test('never asks for photo access; without it, does nothing', () async {
    library.access = LocalPermission.denied;
    expect(await task().run(), BackgroundOutcome.noAccess);
    expect(
      library.permissionRequests,
      0,
      reason: 'a background task must not prompt',
    );
    expect(uploader.uploaded, isEmpty);
  });

  test('with access it still does not prompt', () async {
    await task().run();
    expect(library.permissionRequests, 0);
  });

  test(
    'on mobile data with Wi-Fi only: counts the photos but sends nothing',
    () async {
      unmetered = false;
      expect(await task().run(), BackgroundOutcome.waitingForWifi);
      expect(uploader.uploaded, isEmpty);
      expect((await store.counts()).total, 1, reason: 'counted as waiting');
    },
  );

  test('on mobile data with Wi-Fi only turned off: backs up', () async {
    unmetered = false;
    final settings = const BackupSettings(enabled: true, wifiOnly: false);
    expect(await task(settings: settings).run(), BackgroundOutcome.ran);
    expect(uploader.uploaded, ['a']);
  });

  test('leaves videos out when they are turned off', () async {
    library.add('v', kind: AssetKind.video);
    final settings = const BackupSettings(enabled: true, includeVideos: false);
    await task(settings: settings).run();
    expect(uploader.uploaded, ['a']);
  });

  test('stands back while the app itself is backing up', () async {
    await store.tryLock('the app', DateTime.now());
    expect(await task().run(), BackgroundOutcome.busyElsewhere);
    expect(uploader.uploaded, isEmpty);
  });

  test('an expired session ends quietly and keeps the photo waiting', () async {
    server.sessionExpired = true;
    expect(await task().run(), BackgroundOutcome.signedOut);
    expect(uploader.uploaded, isEmpty);
    expect((await store.counts()).failed, 0);
    expect((await store.get('a'))!.state, BackupState.pending);
  });

  test('settings load reads what the app saved', () async {
    SharedPreferences.setMockInitialValues({
      'backup.enabled': true,
      'backup.wifiOnly': false,
    });
    final settings = await loadBackupSettings();
    expect(settings.enabled, isTrue);
    expect(settings.wifiOnly, isFalse);
    expect(settings.includeVideos, isTrue);
  });

  group('what is noted', () {
    test('a pass renews the session, even with nothing to send', () async {
      library.entries.clear();
      server.renewedToken = 'a-newer-token';
      expect(await task().run(), BackgroundOutcome.ran);
      expect(jsonDecode(session.value!)['token'], 'a-newer-token');
      final health = await loadBackupHealth();
      expect(health.trouble, isNull);
      expect(health.lastGood, isNotNull);
    });

    test('signing out meanwhile is not undone', () async {
      library.entries.clear();
      server.renewedToken = 'a-newer-token';
      final run = task(beforeStore: () => session.value = null).run();
      await run;
      expect(session.value, isNull);
    });

    test('a server that is away, with nothing waiting', () async {
      library.entries.clear();
      server.reachable = false;
      expect(await task().run(), BackgroundOutcome.serverAway);
      final health = await loadBackupHealth();
      expect(health.trouble, BackupTrouble.serverAway);
      expect(health.lastGood, isNull);
    });

    test('a server that does not fit', () async {
      server.serverFit = fit + 1;
      expect(await task().run(), BackgroundOutcome.needsUpdate);
      expect(uploader.uploaded, isEmpty);
    });

    test('an ended session', () async {
      server.sessionExpired = true;
      await task().run();
      expect((await loadBackupHealth()).trouble, BackupTrouble.signedOut);
    });

    test('nothing gets through', () async {
      uploader.answer = (_) => const UploadRetryable('No.');
      expect(await task().run(), BackgroundOutcome.stuck);
      expect((await loadBackupHealth()).trouble, BackupTrouble.stuck);
    });

    test('a full server', () async {
      uploader.answer = (_) => const UploadServerFull();
      expect(await task().run(), BackgroundOutcome.serverFull);
    });

    test('standing back for the app says nothing', () async {
      await store.tryLock('the app', DateTime.now());
      await task().run();
      final health = await loadBackupHealth();
      expect(health.trouble, isNull);
      expect(health.lastGood, isNull);
    });
  });

  group('scheduling', () {
    testWidgets(
      'turning backup on schedules the background task; off cancels it',
      (t) async {
        SharedPreferences.setMockInitialValues({});
        final scheduler = FakeScheduler();
        late final ProviderContainer container;
        await t.runAsync(() async {
          container = await pumpSignedInApp(
            t,
            server,
            overrides: backupOverrides(
              library: library,
              uploader: uploader,
              store: store,
              scheduler: scheduler,
            ),
          );
        });
        await settle(t);
        expect(scheduler.calls, ['cancel'], reason: 'backup starts turned off');

        final settings = container.read(backupSettingsProvider.notifier);
        await t.runAsync(
          () => settings.change((s) => s.copyWith(enabled: true)),
        );
        await settle(t);
        expect(scheduler.calls.last, 'schedule(unmetered)');

        await t.runAsync(
          () => settings.change((s) => s.copyWith(wifiOnly: false)),
        );
        await settle(t);
        expect(scheduler.calls.last, 'schedule(any)');

        await t.runAsync(
          () => settings.change((s) => s.copyWith(enabled: false)),
        );
        await settle(t);
        expect(scheduler.calls.last, 'cancel');
      },
    );

    testWidgets('the schedule is not re-registered when nothing changed', (
      t,
    ) async {
      SharedPreferences.setMockInitialValues({'backup.enabled': true});
      final scheduler = FakeScheduler();
      late final ProviderContainer container;
      await t.runAsync(() async {
        container = await pumpSignedInApp(
          t,
          server,
          overrides: backupOverrides(
            library: library,
            uploader: uploader,
            store: store,
            scheduler: scheduler,
          ),
        );
      });
      await settle(t);
      container.read(backupControllerProvider.notifier).evaluate();
      await settle(t);
      container.read(backupControllerProvider.notifier).evaluate();
      await settle(t);

      expect(scheduler.calls, ['schedule(unmetered)']);
    });
  });
}
