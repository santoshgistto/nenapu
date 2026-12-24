import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/app.dart';
import 'package:nenapu/src/auth/auth_controller.dart';
import 'package:nenapu/src/auth/session_store.dart';
import 'package:nenapu/src/auth/sign_in_screen.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu/src/settings/account.dart';

import '../fake_server.dart';

/// Opens the app signed out. [gallery] is the address of the page when it
/// runs in a browser.
Future<ProviderContainer> _open(
  WidgetTester t,
  FakeServer server, {
  String gallery = '',
  String? at,
  SessionStore? session,
}) async {
  t.view
    ..physicalSize = const Size(400, 900)
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = ProviderContainer(
    overrides: [
      sessionStoreProvider.overrideWithValue(session ?? MemorySessionStore()),
      httpClientFactoryProvider.overrideWithValue(server.client),
      pageServerProvider.overrideWithValue(gallery),
    ],
  );
  addTearDown(c.dispose);
  await c.read(authControllerProvider.notifier).restore();
  if (at != null) c.read(routerProvider).go(at);
  await t.pumpWidget(
    UncontrolledProviderScope(container: c, child: const NenapuApp()),
  );
  await t.pumpAndSettle();
  return c;
}

Finder _field(String label) => find.widgetWithText(TextFormField, label);

Future<void> _press(WidgetTester t, String label) async {
  await t.ensureVisible(find.widgetWithText(FilledButton, label));
  await t.tap(find.widgetWithText(FilledButton, label));
  await t.pumpAndSettle();
}

Future<void> _fillIn(
  WidgetTester t, {
  String? server,
  String? code,
  String password = 'a-long-password',
}) async {
  for (final (label, text) in [
    ('Server address', server),
    ('Setup code', code),
    ('Server name', 'Family photos'),
    ('Your name', 'Asha'),
    ('Email', 'asha@example.com'),
    ('Password', password),
  ]) {
    if (text == null) continue;
    await t.enterText(_field(label), text);
  }
}

String _path(ProviderContainer c) => c.read(routerProvider).state.uri.path;

void main() {
  const gallery = 'http://192.168.1.20:8090';

  group('setting up', () {
    testWidgets('from the link, the code is filled in', (t) async {
      final server = FakeServer()..needsSetup = true;
      final c = await _open(
        t,
        server,
        gallery: gallery,
        at: '/setup?code=K7M4-QX2P',
      );
      expect(_field('Server address'), findsNothing);
      expect(find.text('K7M4-QX2P'), findsOneWidget);
      await _fillIn(t);
      await _press(t, 'Create account');

      expect(c.read(authControllerProvider), isA<SignedIn>());
      expect(find.byTooltip('Settings'), findsOneWidget);
      expect(server.setUpWith, {
        'code': 'K7M4-QX2P',
        'server_name': 'Family photos',
        'name': 'Asha',
        'email': 'asha@example.com',
        'password': 'a-long-password',
      });
      expect(c.read(accountProvider).admin, isTrue);
    });

    testWidgets('the gallery of a new server opens on it', (t) async {
      await _open(t, FakeServer()..needsSetup = true, gallery: gallery);
      expect(find.text('Set up Nenapu'), findsOneWidget);
    });

    testWidgets('the link works where the page is already open', (t) async {
      final c = await _open(
        t,
        FakeServer()..needsSetup = true,
        gallery: gallery,
      );
      c.read(routerProvider).go('/setup?code=K7M4-QX2P');
      await t.pumpAndSettle();
      expect(find.text('K7M4-QX2P'), findsOneWidget);
    });

    testWidgets('a server that is set up opens on sign-in', (t) async {
      final c = await _open(t, FakeServer(), gallery: gallery);
      expect(_path(c), Routes.signIn);
      // Even from an old link.
      c.read(routerProvider).go('/setup?code=K7M4-QX2P');
      await t.pumpAndSettle();
      expect(_path(c), Routes.signIn);
    });

    testWidgets('an older server opens on sign-in', (t) async {
      final c = await _open(
        t,
        FakeServer()..knowsSetup = false,
        gallery: gallery,
      );
      expect(_path(c), Routes.signIn);
      expect(find.text('Sign in to Nenapu'), findsOneWidget);
    });

    testWidgets('the phone app asks for the address and the code', (t) async {
      final server = FakeServer()..needsSetup = true;
      final c = await _open(t, server);
      await t.tap(find.text('Set up a new server'));
      await t.pumpAndSettle();
      await _fillIn(t, server: 'photos.example.com', code: 'k7m4qx2p');
      await _press(t, 'Create account');
      expect(c.read(authControllerProvider), isA<SignedIn>());
    });

    testWidgets('signing in to a new server leads to it', (t) async {
      final c = await _open(t, FakeServer()..needsSetup = true);
      await t.enterText(_field('Server address'), 'photos.example.com');
      await t.enterText(_field('Email'), 'a@example.com');
      await t.enterText(_field('Password'), 'whatever');
      await _press(t, 'Sign in');
      expect(_path(c), Routes.setup);
      expect(find.text('https://photos.example.com'), findsOneWidget);
    });

    for (final (status, code, message) in [
      (
        403,
        'wrong_code',
        "That code isn't right. It changes each time the server starts.",
      ),
      (
        429,
        'too_many_tries',
        'Too many wrong codes. Wait a minute and try again.',
      ),
      (
        400,
        'invalid',
        'The server did not accept that. Check the email and password.',
      ),
      (
        409,
        'already_set_up',
        'This server is already set up. Sign in instead.',
      ),
    ]) {
      testWidgets('$code has its own message', (t) async {
        final server = FakeServer()
          ..needsSetup = true
          ..refusesSetup = (status, code);
        await _open(t, server, gallery: gallery, at: '/setup');
        await _fillIn(t, code: 'AAAA-AAAA');
        await _press(t, 'Create account');
        expect(find.text(message), findsOneWidget);
        // Nothing has to be typed again.
        expect(find.text('asha@example.com'), findsOneWidget);
        expect(find.text('Family photos'), findsOneWidget);
      });
    }

    testWidgets('what is missing is said before asking the server', (t) async {
      final server = FakeServer()..needsSetup = true;
      await _open(t, server, gallery: gallery, at: '/setup');
      final asked = server.requests.length;
      await _fillIn(t, code: 'K7M4-QX2P', password: 'short');
      await _press(t, 'Create account');
      expect(find.text('Use at least 8 characters.'), findsOneWidget);
      expect(server.requests, hasLength(asked));
    });
  });

  group('a temporary password', () {
    Future<void> signIn(WidgetTester t) async {
      await t.enterText(_field('Server address'), 'photos.example.com');
      await t.enterText(_field('Email'), 'a@example.com');
      await t.enterText(_field('Password'), 'correct-password');
      await _press(t, 'Sign in');
    }

    testWidgets('has to be replaced before anything opens', (t) async {
      final server = FakeServer()..mustChangePassword = true;
      final c = await _open(t, server);
      await signIn(t);
      expect(find.text('Choose your password'), findsOneWidget);
      expect(_field('Temporary password'), findsNothing);
      expect(c.read(nenapuClientProvider), isNull);
      for (final path in [Routes.timeline, Routes.settings, Routes.signIn]) {
        c.read(routerProvider).go(path);
        await t.pumpAndSettle();
        expect(find.text('Choose your password'), findsOneWidget);
      }

      await t.enterText(_field('New password'), 'correct-password');
      await _press(t, 'Save');
      expect(
        find.text('Choose a password other than the temporary one.'),
        findsOneWidget,
      );
      await t.enterText(_field('New password'), 'my-own-password');
      await _press(t, 'Save');
      expect(find.byTooltip('Settings'), findsOneWidget);
      expect(server.password, 'my-own-password');
    });

    testWidgets('is still required after closing the app', (t) async {
      final server = FakeServer()..mustChangePassword = true;
      final session = MemorySessionStore();
      await _open(t, server, session: session);
      await signIn(t);
      expect(session.value, isNot(contains('correct-password')));
      await t.pumpWidget(const SizedBox());

      await _open(t, server, session: session);
      expect(find.text('Choose your password'), findsOneWidget);
      await t.enterText(_field('Temporary password'), 'wrong-one');
      await t.enterText(_field('New password'), 'my-own-password');
      await _press(t, 'Save');
      expect(find.text("The temporary password isn't right."), findsOneWidget);
      await t.enterText(_field('Temporary password'), 'correct-password');
      await _press(t, 'Save');
      expect(find.byTooltip('Settings'), findsOneWidget);
    });

    test('is no session to back up with', () async {
      final server = FakeServer()..mustChangePassword = true;
      final session = MemorySessionStore();
      final c = ProviderContainer(
        overrides: [
          sessionStoreProvider.overrideWithValue(session),
          httpClientFactoryProvider.overrideWithValue(server.client),
        ],
      );
      addTearDown(c.dispose);
      await c
          .read(authControllerProvider.notifier)
          .signIn(
            serverUrl: 'photos.example.com',
            email: 'a@example.com',
            password: 'correct-password',
          );
      expect(restoreSession(session.value!), isNull);
    });

    testWidgets('one can sign out instead', (t) async {
      final c = await _open(t, FakeServer()..mustChangePassword = true);
      await signIn(t);
      await t.tap(find.text('Sign out'));
      await t.pumpAndSettle();
      expect(_path(c), Routes.signIn);
    });
  });

  testWidgets('a turned-off account is told so', (t) async {
    await _open(t, FakeServer()..turnedOff = true);
    await t.enterText(_field('Server address'), 'photos.example.com');
    await t.enterText(_field('Email'), 'a@example.com');
    await t.enterText(_field('Password'), 'correct-password');
    await _press(t, 'Sign in');
    expect(
      find.text("This account is turned off. Ask your server's admin."),
      findsOneWidget,
    );
  });

  testWidgets('starting the app brings the account up to date', (t) async {
    final server = FakeServer();
    final session = MemorySessionStore();
    var c = await _open(t, server, session: session);
    await c
        .read(authControllerProvider.notifier)
        .signIn(
          serverUrl: 'photos.example.com',
          email: 'a@example.com',
          password: 'correct-password',
        );
    await t.pumpWidget(const SizedBox());
    server
      ..admin = true
      ..name = 'Asha';
    c = await _open(t, server, session: session);
    expect(c.read(accountProvider).admin, isFalse);
    await c.read(authControllerProvider.notifier).refresh();
    await t.pumpAndSettle();
    expect(c.read(accountProvider).admin, isTrue);
    expect(c.read(accountProvider).name, 'Asha');
    expect(session.value, contains('"admin":true'));

    // Without a connection it stays as it was.
    server.reachable = false;
    await c.read(authControllerProvider.notifier).refresh();
    expect(c.read(authControllerProvider), isA<SignedIn>());
    // A session that has ended, does end.
    server
      ..reachable = true
      ..sessionExpired = true;
    await c.read(authControllerProvider.notifier).refresh();
    expect(c.read(authControllerProvider), isA<SignedOut>());
    await t.pumpAndSettle();
  });
}
