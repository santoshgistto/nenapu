import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/auth/session_store.dart';
import 'package:nenapu/src/backup/background_backup.dart';
import 'package:nenapu/src/backup/backup_controller.dart';
import 'package:nenapu/src/backup/backup_settings.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/backup/local_library.dart';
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
  }) => BackgroundBackup(
    loadSettings: () async => settings,
    session: session,
    library: library,
    isUnmetered: () async => unmetered,
    openStore: () async => store,
    uploaderFor: (client) => uploader,
    httpClientFactory: server.client,
    budget: budget,
  );

  test('backs up new photos', () async {
    expect(await task().run(), BackgroundOutcome.ran);
    expect(uploader.uploaded, ['a']);
    expect((await store.counts()).done, 1);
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
