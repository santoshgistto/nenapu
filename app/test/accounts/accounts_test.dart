import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/accounts/accounts_repository.dart';
import 'package:nenapu/src/accounts/server_account.dart';
import 'package:nenapu/src/auth/auth_controller.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu/src/settings/account.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_server.dart';
import '../signed_in.dart';

FakeServer _family() => FakeServer()
  ..admin = true
  ..name = 'Asha'
  ..addAccount(FakeServer.userId, 'Asha', admin: true, bytes: 84200000000)
  ..addAccount('ravi', 'Ravi', photos: 1234, bytes: 12600000000)
  ..addAccount('priya', 'Priya', disabled: true, photos: 1, bytes: 400000);

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

Finder _button(String label) => find.widgetWithText(FilledButton, label);
Finder _field(String label) => find.widgetWithText(TextFormField, label);

Future<ProviderContainer> _open(
  WidgetTester t,
  FakeServer server, {
  Size window = const Size(400, 900),
}) async {
  final c = await pumpSignedInApp(t, server, window: window);
  c.read(routerProvider).go(Routes.settings);
  await t.pumpAndSettle();
  await _tap(t, find.text('Accounts'));
  return c;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a member has no Accounts', (t) async {
    final c = await pumpSignedInApp(t, FakeServer()..name = 'Ravi');
    c.read(routerProvider).go(Routes.settings);
    await t.pumpAndSettle();
    expect(find.text('Accounts'), findsNothing);
    // Not by its address either.
    c.read(routerProvider).go(Routes.accounts);
    await t.pumpAndSettle();
    expect(find.text('Only an admin can manage accounts.'), findsOneWidget);
  });

  testWidgets('lists everyone with their state and storage', (t) async {
    await _open(t, _family());
    expect(find.text('Home photos'), findsOneWidget);
    expect(find.text('Asha (you)'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);
    expect(find.text('84.2 GB'), findsOneWidget);
    expect(find.text('ravi@example.com'), findsOneWidget);
    expect(find.text('12.6 GB'), findsOneWidget);
    expect(find.text('Turned off'), findsOneWidget);
    expect(find.text('400 KB'), findsOneWidget);
  });

  testWidgets('says how much room is left, and when it gets tight', (t) async {
    final server = _family();
    final c = await _open(t, server);
    expect(find.text('512.3 GB free'), findsOneWidget);
    expect(find.textContaining('Make room soon'), findsNothing);
    server.freeRoom = 9000000000;
    c.invalidate(serverAccountsProvider);
    await t.pumpAndSettle();
    expect(find.text('9 GB free'), findsOneWidget);
    expect(find.textContaining('Make room soon'), findsOneWidget);
  });

  testWidgets('adding someone shows their password once', (t) async {
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final server = _family();
    await _open(t, server);
    await _tap(t, find.text('Add'));
    expect(find.textContaining('can read the files'), findsOneWidget);
    await t.enterText(_field('Name'), 'Meera');
    await t.enterText(_field('Email'), 'ravi@example.com');
    await _tap(t, _button('Add account'));
    expect(find.text('Another account has this email.'), findsOneWidget);

    await t.enterText(_field('Email'), 'meera@example.com');
    await _tap(t, _button('Add account'));
    expect(find.text('TEMP2345WXYZ'), findsOneWidget);
    await _tap(t, find.text('Copy'));
    expect(copied, 'TEMP2345WXYZ');
    // Not closed by a stray tap beside it.
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    await _tap(t, _button('Done'));
    expect(find.text('TEMP2345WXYZ'), findsNothing);
    expect(find.text('Meera'), findsOneWidget);
  });

  testWidgets('says so when the password cannot be copied', (t) async {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.setData'
          ? throw PlatformException(code: 'copy_fail')
          : null,
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _open(t, _family());
    await _tap(t, find.text('Ravi'));
    await _tap(t, find.text('Reset password'));
    await _tap(t, _button('Reset password'));
    await _tap(t, find.text('Copy'));
    expect(
      find.text("Couldn't copy it here. Write it down instead."),
      findsOneWidget,
    );
    expect(find.text('Copied'), findsNothing);
  });

  testWidgets('a password can be reset, after asking', (t) async {
    await _open(t, _family());
    await _tap(t, find.text('Ravi'));
    await _tap(t, find.text('Reset password'));
    expect(find.textContaining('signed out everywhere'), findsOneWidget);
    await _tap(t, _button('Reset password'));
    expect(find.text('TEMP2345WXYZ'), findsOneWidget);
  });

  testWidgets('turning off, and on again', (t) async {
    final server = _family();
    await _open(t, server);
    await _tap(t, find.text('Ravi'));
    expect(find.text('Remove'), findsNothing);
    await _tap(t, find.text('Turn off'));
    await _tap(t, _button('Turn off'));
    expect(server.accounts[1]['disabled'], isTrue);
    expect(find.text('Turned off'), findsNWidgets(2));
    await _tap(t, find.text('Ravi'));
    await _tap(t, find.text('Turn on'));
    expect(server.accounts[1]['disabled'], isFalse);
    expect(find.text('Turned off'), findsOneWidget);
  });

  testWidgets('making an admin, and undoing it', (t) async {
    final server = _family();
    await _open(t, server);
    await _tap(t, find.text('Ravi'));
    await _tap(t, find.text('Make admin'));
    await _tap(t, _button('Make admin'));
    expect(server.accounts[1]['admin'], isTrue);
    await _tap(t, find.text('Ravi'));
    await _tap(t, find.text('Stop being admin'));
    expect(server.accounts[1]['admin'], isFalse);
  });

  testWidgets('removing needs the email', (t) async {
    final server = _family();
    await _open(t, server);
    await _tap(t, find.text('Priya'));
    await _tap(t, find.text('Remove'));
    expect(find.textContaining('1 photo or video (400 KB)'), findsOneWidget);
    expect(t.widget<FilledButton>(_button('Remove')).onPressed, isNull);
    await t.enterText(_field('priya@example.com'), 'priya@example');
    await t.pump();
    expect(t.widget<FilledButton>(_button('Remove')).onPressed, isNull);
    await t.enterText(_field('priya@example.com'), 'Priya@example.com ');
    await t.pump();
    server.accounts[2]['email'] = 'Priya@example.com';
    await _tap(t, _button('Remove'));
    expect(server.accounts, hasLength(2));
    expect(find.text('Priya'), findsNothing);
    expect(find.text('Priya has been removed'), findsOneWidget);
  });

  testWidgets('nothing can be done to oneself here', (t) async {
    await _open(t, _family());
    await _tap(t, find.text('Asha (you)'));
    expect(find.text('Turn off'), findsNothing);
    expect(find.text('Reset password'), findsNothing);
  });

  testWidgets('a refusal is said, and the list read again', (t) async {
    final server = _family();
    await _open(t, server);
    await _tap(t, find.text('Ravi'));
    // Another admin was faster.
    server.accounts.removeAt(1);
    await _tap(t, find.text('Make admin'));
    await _tap(t, _button('Make admin'));
    expect(find.text('That account no longer exists.'), findsOneWidget);
    expect(find.text('Ravi'), findsNothing);
  });

  testWidgets('says so when they cannot be loaded', (t) async {
    final server = _family();
    final c = await pumpSignedInApp(t, server);
    server.reachable = false;
    c.read(routerProvider).go(Routes.accounts);
    await t.pumpAndSettle();
    expect(find.text("Couldn't load the accounts"), findsOneWidget);
    server.reachable = true;
    await _tap(t, find.text('Try again'));
    expect(find.text('Ravi'), findsOneWidget);
  });

  testWidgets('the server can be renamed', (t) async {
    final server = _family();
    await _open(t, server);
    await _tap(t, find.text('Home photos'));
    await t.enterText(_field('Server name'), 'Family');
    await _tap(t, _button('Save'));
    expect(server.serverName, 'Family');
    expect(find.text('Family'), findsOneWidget);
  });

  testWidgets('everyone can change their own name', (t) async {
    final server = FakeServer()..name = 'Ravi';
    final c = await pumpSignedInApp(t, server);
    c.read(routerProvider).go(Routes.settings);
    await t.pumpAndSettle();
    await _tap(t, find.text('Name'));
    await t.enterText(_field('Your name'), 'Ravi K');
    await _tap(t, _button('Save'));
    expect(server.name, 'Ravi K');
    expect(c.read(accountProvider).name, 'Ravi K');
  });

  testWidgets('everyone can change their own password', (t) async {
    final server = FakeServer()..email = 'santosh@example.com';
    final c = await pumpSignedInApp(t, server);
    c.read(routerProvider).go(Routes.settings);
    await t.pumpAndSettle();
    await _tap(t, find.text('Password'));
    await t.enterText(_field('Current password'), 'wrong');
    await t.enterText(_field('New password'), 'short');
    await _tap(t, _button('Save'));
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
    await t.enterText(_field('New password'), 'a-new-password');
    await _tap(t, _button('Save'));
    expect(find.text("The current password isn't right."), findsOneWidget);
    await t.enterText(_field('Current password'), 'correct-password');
    await _tap(t, _button('Save'));
    expect(server.password, 'a-new-password');
    expect(c.read(authControllerProvider), isA<SignedIn>());
    expect(find.text('Password changed'), findsOneWidget);
  });

  for (final window in const [Size(360, 640), Size(1360, 800)]) {
    testWidgets('holds at 200% text size, ${window.width}', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(t, _family(), window: window);
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(
        find.text('Priya'),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await _tap(
        t,
        window.width > 700
            ? find.byTooltip('Actions for Priya')
            : find.text('Priya'),
      );
      expect(t.takeException(), isNull);
      await _tap(t, find.text('Remove'));
      expect(t.takeException(), isNull);
    });
  }

  test('sizes', () {
    expect(formatBytes(0), '0 KB');
    expect(formatBytes(400), '1 KB');
    expect(formatBytes(999999), '1 MB');
    expect(formatBytes(1000000), '1 MB');
    expect(formatBytes(84200000000), '84.2 GB');
    expect(formatBytes(1250000000000), '1.3 TB');
  });
}
