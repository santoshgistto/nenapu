import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/app.dart';
import 'package:nenapu/src/auth/auth_controller.dart';
import 'package:nenapu/src/auth/session_store.dart';
import 'package:nenapu/src/library/asset_picture.dart';
import 'package:pocketbase/pocketbase.dart';

import 'fake_server.dart';

/// A session that is already signed in to [server].
class SignedInAuth extends AuthController {
  SignedInAuth(this.server);

  final FakeServer server;
  NenapuClient? _client;

  @override
  AuthState build() => const SignedIn(
    userId: FakeServer.userId,
    serverUrl: 'https://photos.example.com',
  );

  /// Somebody else signs in.
  void switchAccount() {
    _client = null;
    state = const SignedIn(
      userId: 'other',
      serverUrl: 'https://photos.example.com',
    );
  }

  @override
  NenapuClient get client => _client ??= NenapuClient(
    'https://photos.example.com',
    authStore: AuthStore()
      ..save(
        FakeServer.token,
        RecordModel.fromJson({
          'id': FakeServer.userId,
          'email': 'santosh@example.com',
          'name': server.name,
          'admin': server.admin,
        }),
      ),
    httpClientFactory: server.client,
  );
}

/// A container signed in to [server], with any extra [overrides].
ProviderContainer signedInContainer(
  FakeServer server, {
  List<Override> overrides = const [],
}) {
  final container = ProviderContainer(
    overrides: [
      authControllerProvider.overrideWith(() => SignedInAuth(server)),
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      forgetImagesProvider.overrideWithValue(() async {}),
      // No disk cache in tests: load images directly.
      assetImageBuilderProvider.overrideWithValue(
        (client, asset, size, token) => AssetImageProvider(client, asset, size),
      ),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Pumps the whole app, signed in to [server], in a [window] that is a
/// phone's unless told otherwise.
Future<ProviderContainer> pumpSignedInApp(
  WidgetTester t,
  FakeServer server, {
  List<Override> overrides = const [],
  Size window = const Size(400, 800),
}) async {
  t.view
    ..physicalSize = window
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final container = signedInContainer(server, overrides: overrides);
  await t.pumpWidget(
    UncontrolledProviderScope(container: container, child: const NenapuApp()),
  );
  await t.pumpAndSettle();
  return container;
}
