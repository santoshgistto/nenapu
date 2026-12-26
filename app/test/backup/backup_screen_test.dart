import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/backup/backup_controller.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/library/timeline_controller.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:nenapu_media/nenapu_media.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../find_napi.dart';
import '../fake_server.dart';
import '../signed_in.dart';
import 'backup_fakes.dart';

void main() {
  late FakeLibrary library;
  late FakeUploader uploader;
  late MemoryBackupStore store;
  late FakeServer server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    library = FakeLibrary();
    uploader = FakeUploader();
    store = MemoryBackupStore();
    server = FakeServer();
  });

  Future<ProviderContainer> open(
    WidgetTester t, {
    bool onWifi = true,
    bool supported = true,
    Map<String, Object> settings = const {},
  }) async {
    SharedPreferences.setMockInitialValues(settings);
    late ProviderContainer container;
    // The engine reads real temp files, which needs real async.
    await t.runAsync(() async {
      container = await pumpSignedInApp(
        t,
        server,
        overrides: backupOverrides(
          library: library,
          uploader: uploader,
          store: store,
          onWifi: onWifi,
          supported: supported,
        ),
      );
    });
    container.read(routerProvider).go(Routes.backup);
    await settle(t);
    return container;
  }

  const on = {'backup.enabled': true};

  group('controller', () {
    testWidgets('does nothing until backup is turned on', (t) async {
      library.add('a');
      await open(t);

      expect(uploader.uploaded, isEmpty);
      expect(
        library.permissionRequests,
        0,
        reason: 'no prompt before the user asks',
      );
      expect((await store.counts()).total, 0);
    });

    testWidgets('turned on, permitted and on Wi-Fi: backs up', (t) async {
      library
        ..add('a')
        ..add('b');
      await open(t, settings: on);

      expect(uploader.uploaded.toSet(), {'a', 'b'});
    });

    testWidgets('says when it last worked, and when the server is away', (
      t,
    ) async {
      final container = await open(t, settings: on);
      expect(find.textContaining('Last backup: Today'), findsOneWidget);

      server.reachable = false;
      final later = DateTime.now().add(const Duration(hours: 1));
      await withClock(Clock.fixed(later), () async {
        container.read(backupControllerProvider.notifier).evaluate();
        await settle(t);
      });
      expect(find.text("Your server can't be reached right now"), findsOne);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets(
      'off Wi-Fi with Wi-Fi only: waits, then runs when Wi-Fi returns',
      (t) async {
        library.add('a');
        final container = await open(t, onWifi: false, settings: on);

        expect(uploader.uploaded, isEmpty);
        expect(find.text('Waiting for Wi-Fi'), findsOneWidget);

        (container.read(networkControllerProvider.notifier) as FakeNetwork).set(
          true,
        );
        await settle(t);

        expect(uploader.uploaded, ['a']);
      },
    );

    testWidgets('off Wi-Fi with Wi-Fi only turned off: backs up anyway', (
      t,
    ) async {
      library.add('a');
      await open(t, onWifi: false, settings: {...on, 'backup.wifiOnly': false});

      expect(uploader.uploaded, ['a']);
    });

    testWidgets('videos are left out when turned off', (t) async {
      library
        ..add('p')
        ..add('v', kind: AssetKind.video);
      await open(t, settings: {...on, 'backup.includeVideos': false});

      expect(uploader.uploaded, ['p']);
    });

    testWidgets('new uploads appear in the timeline', (t) async {
      library.add('a');
      final container = await open(t);
      expect(
        container.read(timelineControllerProvider).requireValue.assets,
        isEmpty,
      );

      // The server now holds what the phone uploads.
      server.assets.add(FakeServer.assetJson('remote-a'));
      await t.tap(find.widgetWithText(FilledButton, 'Turn on backup'));
      await settle(t);

      expect(
        container
            .read(timelineControllerProvider)
            .requireValue
            .assets
            .map((a) => a.id),
        ['remote-a'],
      );
    });
  });

  group('waiting count', () {
    testWidgets('new photos are counted even while off Wi-Fi', (t) async {
      library
        ..add('a')
        ..add('b')
        ..add('c');
      await open(t, onWifi: false, settings: on);

      expect(uploader.uploaded, isEmpty);
      expect(find.text('0 of 3 backed up'), findsOneWidget);
      expect(find.text('3 waiting to back up'), findsOneWidget);
      expect(find.text('Waiting for Wi-Fi'), findsOneWidget);
    });

    testWidgets('photos taken after everything was backed up show as waiting', (
      t,
    ) async {
      library.add('a');
      final container = await open(t, settings: on);
      expect(find.text('1 of 1 backed up'), findsOneWidget);
      expect(find.textContaining('waiting to back up'), findsNothing);

      // Wi-Fi drops, then the user takes two pictures and comes back.
      (container.read(networkControllerProvider.notifier) as FakeNetwork).set(
        false,
      );
      await settle(t);
      library
        ..add('b')
        ..add('c');
      container.read(backupControllerProvider.notifier).evaluate();
      await settle(t);

      expect(find.text('1 of 3 backed up'), findsOneWidget);
      expect(find.text('2 waiting to back up'), findsOneWidget);
      expect(uploader.uploaded, ['a']);
    });

    testWidgets('one waiting item is worded in the singular', (t) async {
      library.add('a');
      await open(t, onWifi: false, settings: on);
      expect(find.text('1 waiting to back up'), findsOneWidget);
    });

    testWidgets('the backup button carries the waiting count', (t) async {
      library
        ..add('a')
        ..add('b');
      final container = await open(t, onWifi: false, settings: on);
      container.read(routerProvider).go(Routes.timeline);
      await settle(t);

      final badge = find.descendant(
        of: find.byTooltip('Backup: 2 waiting'),
        matching: find.byType(Badge),
      );
      expect(badge, findsOneWidget);
      expect(
        find.descendant(of: badge, matching: find.text('2')),
        findsOneWidget,
      );
    });

    testWidgets('no badge when nothing is waiting', (t) async {
      library.add('a');
      final container = await open(t, settings: on);
      container.read(routerProvider).go(Routes.timeline);
      await settle(t);
      expect(t.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
    });

    testWidgets('no badge while backup is turned off', (t) async {
      library.add('a');
      final container = await open(t);
      container.read(routerProvider).go(Routes.timeline);
      await settle(t);
      expect(t.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
    });

    testWidgets('backup starts when the app opens, without visiting Backup', (
      t,
    ) async {
      library.add('a');
      SharedPreferences.setMockInitialValues(on);
      await t.runAsync(() async {
        await pumpSignedInApp(
          t,
          server,
          overrides: backupOverrides(
            library: library,
            uploader: uploader,
            store: store,
          ),
        );
      });
      await settle(t);

      expect(uploader.uploaded, ['a']);
    });
  });

  group('screen', () {
    testWidgets('first visit invites turning backup on', (t) async {
      await open(t);
      expect(
        find.text("Back up this phone's photos to your server"),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(FilledButton, 'Turn on backup'),
        findsOneWidget,
      );
    });

    testWidgets('turning it on asks for access and starts', (t) async {
      library.add('a');
      await open(t);

      await t.tap(find.widgetWithText(FilledButton, 'Turn on backup'));
      await settle(t);

      expect(library.permissionRequests, greaterThan(0));
      expect(uploader.uploaded, ['a']);
      expect(find.text('1 of 1 backed up'), findsOneWidget);
      expect(find.text('Up to date'), findsOneWidget);
      expect(find.byNapi(NapiPose.saved), findsOneWidget);
    });

    testWidgets('denied access explains and offers Settings', (t) async {
      library
        ..access = LocalPermission.denied
        ..add('a');
      await open(t, settings: on);

      expect(
        find.text('Nenapu needs access to your photos to back them up.'),
        findsOneWidget,
      );
      await t.tap(find.widgetWithText(FilledButton, 'Open Settings'));
      await settle(t);
      expect(library.settingsOpened, 1);
      expect(uploader.uploaded, isEmpty);
    });

    testWidgets('limited access says only selected photos are backed up', (
      t,
    ) async {
      library
        ..access = LocalPermission.limited
        ..add('a');
      await open(t, settings: on);

      expect(
        find.text('Only selected photos will be backed up'),
        findsOneWidget,
      );
      expect(uploader.uploaded, ['a']);
    });

    group('places', () {
      final hidden = find.text('Locations are not backed up');

      testWidgets('nothing is said when they are allowed or unknown', (
        t,
      ) async {
        for (final location in [true, null]) {
          library.location = location;
          await open(t, settings: on);
          expect(hidden, findsNothing);
        }
        expect(library.locationRequests, 0);
      });

      testWidgets('kept back: says so, and asks on request', (t) async {
        library
          ..location = false
          ..thinksFor = const Duration(seconds: 2);
        await open(t, settings: on);
        expect(hidden, findsOneWidget);
        expect(library.locationRequests, 0);

        final allow = find.widgetWithText(OutlinedButton, 'Allow');
        await t.ensureVisible(allow);
        await t.tap(allow);
        await t.pump(library.thinksFor);
        await settle(t);
        expect(library.locationRequests, 1);
        expect(library.settingsOpened, 0);
        expect(hidden, findsNothing);
      });

      testWidgets('when Android does not ask any more, opens Settings', (
        t,
      ) async {
        library
          ..location = false
          ..allowsLocation = false;
        await open(t, settings: on);
        final allow = find.widgetWithText(OutlinedButton, 'Allow');
        await t.ensureVisible(allow);
        await t.tap(allow);
        await t.pump(library.thinksFor);
        await settle(t);
        expect(library.settingsOpened, 1);
        expect(hidden, findsOneWidget);
      });
    });

    testWidgets('progress uses thousands separators', (t) async {
      await store.addPending([for (var i = 0; i < 5310; i++) 'old$i']);
      for (var i = 0; i < 1204; i++) {
        await store.update(
          (await store.get('old$i'))!.copyWith(state: BackupState.done),
        );
      }
      // Wi-Fi only and off Wi-Fi, so the numbers stay put.
      await open(t, onWifi: false, settings: on);

      expect(find.text('1,204 of 5,310 backed up'), findsOneWidget);
    });

    testWidgets(
      'failed items are listed with their reason, and can be retried',
      (t) async {
        library
          ..add('good')
          ..add('bad');
        uploader.rejected['bad'] = 'The server says this file is too large.';
        await open(t, settings: on);

        expect(find.text("1 couldn't be backed up"), findsOneWidget);
        expect(
          find.text('The server says this file is too large.'),
          findsOneWidget,
        );

        uploader.rejected.clear();
        await t.tap(find.widgetWithText(OutlinedButton, 'Retry'));
        await settle(t);

        expect(uploader.uploaded.toSet(), {'good', 'bad'});
        expect(find.text("1 couldn't be backed up"), findsNothing);
      },
    );

    testWidgets('the switches change the saved settings', (t) async {
      await open(t, settings: on);

      await t.tap(find.widgetWithText(SwitchListTile, 'Use Wi-Fi only'));
      await settle(t);
      await t.tap(find.widgetWithText(SwitchListTile, 'Include videos'));
      await settle(t);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('backup.wifiOnly'), isFalse);
      expect(prefs.getBool('backup.includeVideos'), isFalse);
    });

    testWidgets('turning backup off stops it', (t) async {
      library.add('a');
      final container = await open(t, settings: on);

      await t.tap(
        find.widgetWithText(SwitchListTile, 'Back up photos and videos'),
      );
      await settle(t);
      library.add('later');
      container.read(backupControllerProvider.notifier).evaluate();
      await settle(t);

      expect(uploader.uploaded, ['a']);
    });

    testWidgets('in a browser it says backup runs from the phone app', (
      t,
    ) async {
      await open(t, supported: false, settings: on);
      expect(
        find.text('Backup runs from the Nenapu app on your phone.'),
        findsOneWidget,
      );
      expect(library.permissionRequests, 0);
    });
  });
}

/// Lets real file and timer work finish, then settles the frames.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 14; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await t.pump();
  }
  await t.pumpAndSettle();
}
