import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/app.dart';
import 'package:nenapu/src/auth/auth_controller.dart';
import 'package:nenapu/src/auth/session_store.dart';
import 'package:nenapu/src/auth/sign_in_screen.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu/src/settings/account.dart';
import 'package:nenapu/src/setup/ready_screen.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../find_napi.dart';
import '../backup/backup_fakes.dart';
import '../fake_server.dart';

/// Opens the app signed out. [gallery] is the address of the page when it
/// runs in a browser.
Future<ProviderContainer> _open(
  WidgetTester t,
  FakeServer server, {
  String gallery = '',
  String? at,
  SessionStore? session,
  bool phone = false,
  Size window = const Size(400, 900),
}) async {
  t.view
    ..physicalSize = window
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = ProviderContainer(
    overrides: [
      sessionStoreProvider.overrideWithValue(session ?? MemorySessionStore()),
      httpClientFactoryProvider.overrideWithValue(server.client),
      pageServerProvider.overrideWithValue(gallery),
      ...backupOverrides(
        library: FakeLibrary(),
        uploader: FakeUploader(),
        store: MemoryBackupStore(),
        supported: phone,
      ),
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
  ]) {
    if (text != null) await t.enterText(_field(label), text);
  }
  await _press(t, 'Next');
  for (final (label, text) in [
    ('Your name', 'Asha'),
    ('Email', 'asha@example.com'),
    ('Password', password),
  ]) {
    await t.enterText(_field(label), text);
  }
}

String _path(ProviderContainer c) => c.read(routerProvider).state.uri.path;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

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
      expect(find.text('Your server is ready'), findsOneWidget);
      expect(find.byNapi(NapiPose.saved), findsOneWidget);
      expect(find.text(gallery), findsOneWidget);
      await _press(t, 'Open Nenapu');
      expect(find.byTooltip('Settings'), findsOneWidget);
      expect(find.text('Set up backup'), findsNothing);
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
      expect(find.text('Set up your server'), findsOneWidget);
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
        final aboutCode = status == 403 || status == 429;
        expect(
          find.text(aboutCode ? 'Family photos' : 'asha@example.com'),
          findsOneWidget,
        );
        if (aboutCode) {
          await _press(t, 'Next');
          expect(find.text('asha@example.com'), findsOneWidget);
          expect(find.text(message), findsNothing);
        }
      });
    }

    testWidgets('the phone app checks the server before going on', (t) async {
      final server = FakeServer();
      await _open(t, server, at: '/setup');
      await t.enterText(_field('Server address'), 'photos.example.com');
      await t.enterText(_field('Setup code'), 'K7M4-QX2P');
      await t.enterText(_field('Server name'), 'Family photos');
      await _press(t, 'Next');
      expect(
        find.text('This server is already set up. Sign in instead.'),
        findsOneWidget,
      );
      server.reachable = false;
      await _press(t, 'Next');
      expect(find.textContaining("Can't reach that address"), findsOneWidget);
      expect(find.text('Step 1 of 2'), findsOneWidget);
    });

    testWidgets('one can go a step back', (t) async {
      await _open(
        t,
        FakeServer()..needsSetup = true,
        gallery: gallery,
        at: '/setup',
      );
      await _fillIn(t, code: 'K7M4-QX2P');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Step 1 of 2'), findsOneWidget);
      expect(find.text('K7M4-QX2P'), findsOneWidget);
      await _press(t, 'Next');
      expect(find.text('Asha'), findsOneWidget);
    });

    testWidgets('on a phone it ends with backup', (t) async {
      final c = await _open(t, FakeServer()..needsSetup = true, phone: true);
      await t.tap(find.text('Set up a new server'));
      await t.pumpAndSettle();
      await _fillIn(t, server: 'photos.example.com', code: 'K7M4QX2P');
      await _press(t, 'Create account');
      expect(find.text('Back up this phone'), findsOneWidget);
      await _press(t, 'Turn on backup');
      expect(_path(c), Routes.backup);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(_path(c), Routes.timeline);
    });

    testWidgets('it leads to adding someone', (t) async {
      final c = await _open(
        t,
        FakeServer()..needsSetup = true,
        gallery: gallery,
        at: '/setup',
      );
      await _fillIn(t, code: 'K7M4QX2P');
      await _press(t, 'Create account');
      await t.tap(find.text('Add someone'));
      await t.pumpAndSettle();
      expect(_path(c), Routes.accounts);
    });

    test('an address that phones cannot use', () {
      expect(worksOnlyHere('http://localhost:8090'), isTrue);
      expect(worksOnlyHere('http://127.0.0.1:8090'), isTrue);
      expect(worksOnlyHere('http://192.168.1.20:8090'), isFalse);
      expect(worksOnlyHere('https://photos.example.com'), isFalse);
    });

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

  for (final (window, wide) in const [
    (Size(1440, 900), true),
    (Size(900, 480), true),
    (Size(899, 900), false),
    (Size(1000, 400), false),
    (Size(360, 640), false),
  ]) {
    testWidgets('sign-in and setup fit $window', (t) async {
      await _open(t, FakeServer(), window: window);
      expect(
        find.text('Your photos, on your own server'),
        wide ? findsOneWidget : findsNothing,
      );
      expect(find.bySemanticsLabel('Nenapu'), findsOneWidget);
      await t.ensureVisible(find.text('Set up a new server'));
      await t.pumpAndSettle();
      await t.tap(find.text('Set up a new server'));
      await t.pumpAndSettle();
      expect(find.text('Step 1 of 2'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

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
