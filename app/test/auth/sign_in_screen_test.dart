import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/app.dart';
import 'package:nenapu/src/auth/auth_controller.dart';
import 'package:nenapu/src/auth/session_store.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../find_napi.dart';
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
  testWidgets('welcomes with Napi and the name', (t) async {
    addTearDown(t.view.reset);
    t.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    await _pump(t, FakeServer());
    expect(find.byNapi(NapiPose.welcome), findsOneWidget);
    final button = find.widgetWithText(FilledButton, 'Sign in');
    expect(button.hitTestable(), findsOneWidget);

    // A short screen keeps the button instead.
    t.view.physicalSize = const Size(360, 640);
    await t.pumpAndSettle();
    expect(find.byType(Napi), findsNothing);
    expect(button.hitTestable(), findsOneWidget);
    expect(find.bySemanticsLabel('Nenapu'), findsOneWidget);
  });

  testWidgets('on a computer Napi waves from the photos', (t) async {
    addTearDown(t.view.reset);
    t.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    await _pump(t, FakeServer());
    expect(find.byType(Prints), findsOneWidget);
    expect(find.byNapi(NapiPose.welcome), findsOneWidget);
  });

  for (final (brightness, asset) in [
    (Brightness.light, 'assets/logo/wordmark.png'),
    (Brightness.dark, 'assets/logo/wordmark_dark.png'),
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
    expect(find.byTooltip('Settings'), findsOneWidget);
  });

  testWidgets('wrong password shows its message and stays put', (t) async {
    await _pump(t, FakeServer());
    await _submit(t, password: 'nope');

    expect(find.text('Wrong email or password.'), findsOneWidget);
    expect(find.text('Sign in to Nenapu'), findsOneWidget);
  });

  testWidgets('after too many wrong passwords it says to wait', (t) async {
    await _pump(t, FakeServer()..refusesGuesses = true);
    await _submit(t);
    expect(find.textContaining('Too many wrong passwords'), findsOneWidget);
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
    expect(find.byTooltip('Settings'), findsOneWidget);
  });
}
