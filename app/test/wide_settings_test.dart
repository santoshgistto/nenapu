import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_server.dart';
import 'signed_in.dart';

/// Settings in a window with a side bar.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  FakeServer family() => FakeServer()
    ..admin = true
    ..name = 'Asha'
    ..addAccount(FakeServer.userId, 'Asha', admin: true)
    ..addAccount('ravi', 'Ravi')
    ..addAlbum('Trip');

  Future<ProviderContainer> open(
    WidgetTester t, {
    FakeServer? server,
    Size window = const Size(1360, 800),
  }) async {
    final c = await pumpSignedInApp(t, server ?? family(), window: window);
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    return c;
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  String path(ProviderContainer c) => c.read(routerProvider).state.uri.path;
  Finder sideBar(String label) => find.descendant(
    of: find.byType(NenapuFrame),
    matching: find.text(label).hitTestable(),
  );
  Finder section(String label) => find.descendant(
    of: find.byKey(const ValueKey('settings sections')),
    matching: find.text(label),
  );
  Finder title(String label) => find.widgetWithText(AppBar, label);

  for (final window in const [Size(1360, 800), Size(768, 1024)]) {
    testWidgets('the side bar stays, ${window.width}', (t) async {
      final c = await open(t, window: window);
      expect(sideBar('Albums'), findsOneWidget);
      expect(title('Your account'), findsOneWidget);
      expect(find.byType(BackButton).hitTestable(), findsNothing);

      await tap(t, sideBar('Albums'));
      expect(path(c), Routes.albums);
      expect(find.text('Trip'), findsOneWidget);
    });
  }

  testWidgets('each section opens beside the list', (t) async {
    final c = await open(t);
    await tap(t, section('Accounts'));
    expect(path(c), Routes.accounts);
    expect(title('Accounts'), findsOneWidget);
    expect(find.text('Ravi'), findsOneWidget);
    expect(section('Your account'), findsOneWidget);

    await tap(t, section('Backup'));
    expect(path(c), Routes.backup);
    expect(title('Backup'), findsOneWidget);
    expect(section('Accounts'), findsOneWidget);

    await tap(t, section('About'));
    expect(path(c), Routes.about);
    expect(find.text('https://photos.example.com'), findsOneWidget);
    expect(find.text('Licences'), findsOneWidget);

    await tap(t, section('Your account'));
    expect(path(c), Routes.settings);
    expect(find.text('Sign out'), findsOneWidget);
  });

  testWidgets('the account button does not pile up pages', (t) async {
    final c = await open(t);
    await tap(t, section('About'));
    await tap(t, find.byTooltip('Settings').hitTestable());
    expect(path(c), Routes.settings);
    c.read(routerProvider).pop();
    await t.pumpAndSettle();
    expect(path(c), Routes.timeline);
  });

  testWidgets('a member sees no Accounts', (t) async {
    await open(t, server: FakeServer()..name = 'Ravi');
    expect(section('Your account'), findsOneWidget);
    expect(section('Accounts'), findsNothing);
  });

  testWidgets('what can be done to a person is a menu beside them', (t) async {
    final server = family();
    await open(t, server: server);
    await tap(t, section('Accounts'));
    expect(find.byTooltip('Actions for Ravi'), findsOneWidget);
    expect(find.byTooltip('Actions for Asha'), findsNothing);
    await tap(t, find.byTooltip('Actions for Ravi'));
    expect(find.byType(BottomSheet), findsNothing);
    final menu = t.getRect(find.widgetWithText(MenuItemButton, 'Turn off'));
    final button = t.getRect(find.byTooltip('Actions for Ravi'));
    expect((menu.right - button.right).abs(), lessThan(240));

    await tap(t, find.text('Turn off'));
    await tap(t, find.widgetWithText(FilledButton, 'Turn off'));
    expect(server.accounts[1]['disabled'], isTrue);
  });

  testWidgets('a phone keeps the plain list', (t) async {
    await open(t, window: const Size(400, 900));
    expect(title('Settings'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings sections')), findsNothing);
    expect(find.byType(BackButton), findsOneWidget);
    for (final entry in [
      'Name',
      'Password',
      'Accounts',
      'Backup',
      'Licences',
    ]) {
      expect(find.text(entry), findsOneWidget);
    }
    await tap(t, find.text('Accounts'));
    await tap(t, find.text('Ravi'));
    expect(find.byType(BottomSheet), findsOneWidget);
  });
}
