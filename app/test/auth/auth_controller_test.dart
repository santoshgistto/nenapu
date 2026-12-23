import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/api/server_url.dart';
import 'package:nenapu/src/auth/auth_controller.dart';
import 'package:nenapu/src/auth/session_store.dart';

import '../fake_server.dart';

const _url = 'https://photos.example.com';

({ProviderContainer container, MemorySessionStore store}) _setup(
  FakeServer server, {
  MemorySessionStore? store,
}) {
  final sessionStore = store ?? MemorySessionStore();
  final container = ProviderContainer(
    overrides: [
      sessionStoreProvider.overrideWithValue(sessionStore),
      httpClientFactoryProvider.overrideWithValue(server.client),
    ],
  );
  addTearDown(container.dispose);
  return (container: container, store: sessionStore);
}

void main() {
  test('signIn stores the session and exposes SignedIn', () async {
    final s = _setup(FakeServer());
    final auth = s.container.read(authControllerProvider.notifier);

    await auth.signIn(
      serverUrl: 'photos.example.com',
      email: 'a@example.com',
      password: 'correct-password',
    );

    final state = s.container.read(authControllerProvider);
    expect(state, isA<SignedIn>());
    expect((state as SignedIn).userId, FakeServer.userId);
    expect(state.serverUrl, _url);
    expect(await s.store.read(), isNotNull);
  });

  test(
    'wrong password leaves SignedOut and throws InvalidCredentials',
    () async {
      final s = _setup(FakeServer());
      final auth = s.container.read(authControllerProvider.notifier);

      await expectLater(
        auth.signIn(serverUrl: _url, email: 'a@example.com', password: 'nope'),
        throwsA(isA<InvalidCredentials>()),
      );
      expect(s.container.read(authControllerProvider), isA<SignedOut>());
      expect(await s.store.read(), isNull);
    },
  );

  test('unreachable server throws ServerCheckFailure.unreachable', () async {
    final s = _setup(FakeServer(reachable: false));
    final auth = s.container.read(authControllerProvider.notifier);

    await expectLater(
      auth.signIn(serverUrl: _url, email: 'a@example.com', password: 'x'),
      throwsA(ServerCheckFailure.unreachable),
    );
    expect(s.container.read(authControllerProvider), isA<SignedOut>());
  });

  test('an address that is not Nenapu throws notNenapu', () async {
    final s = _setup(FakeServer(isNenapu: false));
    final auth = s.container.read(authControllerProvider.notifier);

    await expectLater(
      auth.signIn(serverUrl: _url, email: 'a@example.com', password: 'x'),
      throwsA(ServerCheckFailure.notNenapu),
    );
  });

  test(
    'http to a public address throws insecureNotAllowed, no request sent',
    () async {
      final server = FakeServer();
      final s = _setup(server);
      final auth = s.container.read(authControllerProvider.notifier);

      await expectLater(
        auth.signIn(
          serverUrl: 'http://photos.example.com',
          email: 'a@example.com',
          password: 'correct-password',
        ),
        throwsA(ServerCheckFailure.insecureNotAllowed),
      );
      expect(server.requests, isEmpty);
    },
  );

  test(
    'restore() with a saved session yields SignedIn without a network call',
    () async {
      final first = _setup(FakeServer());
      await first.container
          .read(authControllerProvider.notifier)
          .signIn(
            serverUrl: _url,
            email: 'a@example.com',
            password: 'correct-password',
          );

      final server = FakeServer();
      final second = _setup(server, store: first.store);
      await second.container.read(authControllerProvider.notifier).restore();

      final state = second.container.read(authControllerProvider);
      expect(state, isA<SignedIn>());
      expect((state as SignedIn).userId, FakeServer.userId);
      expect(server.requests, isEmpty);
    },
  );

  test('restore() with nothing saved stays SignedOut', () async {
    final s = _setup(FakeServer());
    await s.container.read(authControllerProvider.notifier).restore();
    expect(s.container.read(authControllerProvider), isA<SignedOut>());
  });

  test(
    'restore() with corrupt saved data stays SignedOut and clears it',
    () async {
      final store = MemorySessionStore()..value = 'not json';
      final s = _setup(FakeServer(), store: store);
      await s.container.read(authControllerProvider.notifier).restore();
      expect(s.container.read(authControllerProvider), isA<SignedOut>());
      expect(await store.read(), isNull);
    },
  );

  test('the client sends the session token', () async {
    final server = FakeServer();
    final s = _setup(server);
    await s.container
        .read(authControllerProvider.notifier)
        .signIn(
          serverUrl: _url,
          email: 'a@example.com',
          password: 'correct-password',
        );

    final client = s.container.read(nenapuClientProvider)!;
    final result = await client.exists('a' * 64);

    expect(result.exists, isFalse);
    expect(server.requests.last.headers['Authorization'], FakeServer.token);
  });

  test('a 401 from any request signs the user out', () async {
    final server = FakeServer();
    final s = _setup(server);
    await s.container
        .read(authControllerProvider.notifier)
        .signIn(
          serverUrl: _url,
          email: 'a@example.com',
          password: 'correct-password',
        );
    final client = s.container.read(nenapuClientProvider)!;

    server.sessionExpired = true;
    await expectLater(client.exists('a' * 64), throwsA(isA<Unauthorized>()));

    expect(s.container.read(authControllerProvider), isA<SignedOut>());
    expect(await s.store.read(), isNull);
    expect(s.container.read(nenapuClientProvider), isNull);
  });

  test('signOut clears the session', () async {
    final s = _setup(FakeServer());
    final auth = s.container.read(authControllerProvider.notifier);
    await auth.signIn(
      serverUrl: _url,
      email: 'a@example.com',
      password: 'correct-password',
    );

    await auth.signOut();

    expect(s.container.read(authControllerProvider), isA<SignedOut>());
    expect(await s.store.read(), isNull);
  });
}
