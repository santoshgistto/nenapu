import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/app.dart';
import 'package:nenapu/src/auth/auth_controller.dart';
import 'package:nenapu/src/auth/session_store.dart';

import '../fake_server.dart';

Future<ProviderContainer> _pump(WidgetTester t, FakeServer server) async {
  final container = ProviderContainer(
    overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      httpClientFactoryProvider.overrideWithValue(server.client),
    ],
  );
  addTearDown(container.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(container: container, child: const NenapuApp()),
  );
  await t.pumpAndSettle();
  return container;
}

Future<void> _submit(
  WidgetTester t, {
  String server = 'photos.example.com',
  String email = 'a@example.com',
  String password = 'correct-password',
}) async {
  await t.enterText(
    find.widgetWithText(TextFormField, 'Server address'),
    server,
  );
  await t.enterText(find.widgetWithText(TextFormField, 'Email'), email);
  await t.enterText(find.widgetWithText(TextFormField, 'Password'), password);
  await t.tap(find.widgetWithText(FilledButton, 'Sign in'));
  await t.pumpAndSettle();
}

void main() {
  for (final (brightness, asset) in [
    (Brightness.light, 'assets/logo/mark.png'),
    (Brightness.dark, 'assets/logo/mark_dark.png'),
  ]) {
    testWidgets('the logo suits ${brightness.name} mode', (t) async {
      t.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      await _pump(t, FakeServer());

      final logo = t.widget<Image>(find.byType(Image));
      expect((logo.image as AssetImage).assetName, asset);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('a correct sign-in opens the app', (t) async {
    final container = await _pump(t, FakeServer());
    await _submit(t);

    expect(container.read(authControllerProvider), isA<SignedIn>());
    expect(find.text('Sign in to Nenapu'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('wrong password shows its message and stays put', (t) async {
    await _pump(t, FakeServer());
    await _submit(t, password: 'nope');

    expect(find.text('Wrong email or password.'), findsOneWidget);
    expect(find.text('Sign in to Nenapu'), findsOneWidget);
  });

  testWidgets('unreachable server shows its message', (t) async {
    await _pump(t, FakeServer(reachable: false));
    await _submit(t);

    expect(
      find.text(
        "Can't reach that address. Check it and that the server is on.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('an address that is not Nenapu shows its message', (t) async {
    await _pump(t, FakeServer(isNenapu: false));
    await _submit(t);

    expect(find.text("That address isn't a Nenapu server."), findsOneWidget);
  });

  testWidgets('http to a public address shows its message', (t) async {
    await _pump(t, FakeServer());
    await _submit(t, server: 'http://photos.example.com');

    expect(
      find.text('Use https for servers outside your home network.'),
      findsOneWidget,
    );
  });

  testWidgets('empty fields are flagged without contacting the server', (
    t,
  ) async {
    final server = FakeServer();
    await _pump(t, server);
    await t.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await t.pumpAndSettle();

    expect(find.text('Enter your server address.'), findsOneWidget);
    expect(find.text('Enter your email.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    expect(server.requests, isEmpty);
  });

  testWidgets('an error clears when the user tries again successfully', (
    t,
  ) async {
    await _pump(t, FakeServer());
    await _submit(t, password: 'nope');
    expect(find.text('Wrong email or password.'), findsOneWidget);

    await _submit(t);
    expect(find.byType(NavigationBar), findsOneWidget);
  });
}
