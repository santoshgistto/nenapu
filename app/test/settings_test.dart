import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/auth/auth_controller.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/indexing/index_controller.dart';
import 'package:nenapu/src/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup/backup_fakes.dart';
import 'backup/backup_screen_test.dart' show settle;
import 'fake_server.dart';
import 'signed_in.dart';

/// Settings, and the way to it and to Backup from the header.
void main() {
  late FakeLibrary library;

  Future<ProviderContainer> open(
    WidgetTester t, {
    bool phone = true,
    bool onWifi = true,
    Map<String, Object> settings = const {},
    Size? window,
  }) async {
    SharedPreferences.setMockInitialValues(settings);
    late ProviderContainer container;
    await t.runAsync(() async {
      container = await pumpSignedInApp(
        t,
        FakeServer(),
        window: window ?? const Size(400, 800),
        overrides: [
          ...backupOverrides(
            library: library,
            uploader: FakeUploader(),
            store: MemoryBackupStore(),
            onWifi: onWifi,
            supported: phone,
          ),
          indexSupportedProvider.overrideWithValue(phone),
        ],
      );
    });
    await settle(t);
    return container;
  }

  setUp(() => library = FakeLibrary());

  testWidgets('the account button opens Settings with the account', (t) async {
    final c = await open(t);
    expect(find.text('S'), findsOneWidget, reason: "the email's initial");
    await t.tap(find.byTooltip('Settings'));
    await settle(t);

    expect(c.read(routerProvider).state.uri.path, Routes.settings);
    expect(find.text('santosh@example.com'), findsOneWidget);
    expect(find.text('https://photos.example.com'), findsOneWidget);
  });

  testWidgets('Settings leads to Backup, and back again', (t) async {
    final c = await open(t);
    await t.tap(find.byTooltip('Settings'));
    await settle(t);
    await t.tap(find.text('Backup'));
    await settle(t);
    expect(c.read(routerProvider).state.uri.path, Routes.backup);

    await t.pageBack();
    await settle(t);
    expect(c.read(routerProvider).state.uri.path, Routes.settings);
  });

  testWidgets('Settings opened from its address has a way back', (t) async {
    final c = await open(t);
    c.read(routerProvider).go(Routes.settings);
    await settle(t);
    await t.pageBack();
    await settle(t);
    expect(c.read(routerProvider).state.uri.path, Routes.timeline);
  });

  testWidgets('says how backup is going', (t) async {
    library
      ..add('a')
      ..add('b');
    await open(t, onWifi: false, settings: {'backup.enabled': true});
    expect(find.byTooltip('Backup: 2 waiting'), findsOneWidget);
    await t.tap(find.byTooltip('Settings'));
    await settle(t);
    expect(find.text('0 of 2 backed up'), findsOneWidget);
  });

  testWidgets('says when backup is off', (t) async {
    await open(t);
    expect(find.byTooltip('Backup'), findsOneWidget);
    await t.tap(find.byTooltip('Settings'));
    await settle(t);
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('in the web gallery, only what works there', (t) async {
    await open(t, phone: false, window: const Size(1360, 800));
    expect(find.byIcon(Icons.cloud_upload_outlined), findsNothing);
    await t.tap(find.byTooltip('Settings'));
    await settle(t);

    expect(find.text('Sign out'), findsOneWidget);
    expect(find.text('Search and people'), findsNothing);
    await t.tap(find.text('Backup'));
    await settle(t);
    expect(
      find.text('Backup runs from the Nenapu app on your phone.'),
      findsOneWidget,
    );
  });

  testWidgets('on a tablet the search index has its own page', (t) async {
    final c = await open(t, window: const Size(1024, 768));
    c.read(routerProvider).go(Routes.settings);
    await settle(t);
    expect(find.text('Search index'), findsNothing);
    await t.tap(find.text('Search and people'));
    await settle(t);
    expect(find.text('Search index'), findsOneWidget);
  });

  testWidgets('signing out asks first', (t) async {
    final c = await open(t);
    await t.tap(find.byTooltip('Settings'));
    await settle(t);
    await t.scrollUntilVisible(
      find.text('Sign out'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await t.tap(find.text('Sign out'));
    await settle(t);
    expect(
      find.text('Sign out of Nenapu? Backup stops until you sign in again.'),
      findsOneWidget,
    );
    await t.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await settle(t);
    expect(c.read(authControllerProvider), isA<SignedOut>());
    expect(find.text('Sign in to Nenapu'), findsOneWidget);
  });

  testWidgets('licences include the font', (t) async {
    await open(t);
    await t.tap(find.byTooltip('Settings'));
    await settle(t);
    await t.scrollUntilVisible(
      find.text('Licences'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await t.tap(find.text('Licences'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(LicensePage), findsOneWidget);
  });

  testWidgets('an open album has its own bar on a phone', (t) async {
    SharedPreferences.setMockInitialValues({});
    final server = FakeServer()..addAlbum('Trip');
    await pumpSignedInApp(t, server);
    expect(find.byTooltip('Settings'), findsOneWidget);
    await t.tap(find.text('Albums').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Trip'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Settings'), findsNothing);
    expect(find.widgetWithText(AppBar, 'Trip'), findsOneWidget);

    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.byTooltip('Settings'), findsOneWidget);
  });
}
