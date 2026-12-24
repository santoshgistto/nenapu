import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/app.dart';
import 'package:nenapu/src/auth/auth_controller.dart';
import 'package:nenapu/src/library/asset_picture.dart';
import 'package:nenapu/src/router.dart';
import 'package:pocketbase/pocketbase.dart';

import 'fake_server.dart';

class _SignedInAuth extends AuthController {
  final _server = FakeServer();
  NenapuClient? _client;

  @override
  AuthState build() =>
      const SignedIn(userId: 'u1', serverUrl: 'https://photos.example.com');

  @override
  NenapuClient get client => _client ??= NenapuClient(
    'https://photos.example.com',
    authStore: AuthStore()
      ..save(FakeServer.token, RecordModel.fromJson({'id': FakeServer.userId})),
    httpClientFactory: _server.client,
  );
}

Future<ProviderContainer> _pump(WidgetTester t, {bool signedIn = false}) async {
  t.view
    ..physicalSize = const Size(400, 800)
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final container = ProviderContainer(
    overrides: [
      if (signedIn) authControllerProvider.overrideWith(_SignedInAuth.new),
      assetImageBuilderProvider.overrideWithValue(
        (client, asset, size, token) => AssetImageProvider(client, asset, size),
      ),
    ],
  );
  addTearDown(container.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(container: container, child: const NenapuApp()),
  );
  await t.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('signed-out app opens on sign-in', (t) async {
    await _pump(t);
    expect(find.text('Sign in to Nenapu'), findsOneWidget);
  });

  testWidgets('signed-out user is sent to sign-in from any route', (t) async {
    final container = await _pump(t);
    container.read(routerProvider).go(Routes.albums);
    await t.pumpAndSettle();
    expect(find.text('Sign in to Nenapu'), findsOneWidget);
  });

  testWidgets('signed-in app opens on the timeline with two tabs', (t) async {
    await _pump(t, signedIn: true);
    expect(find.text('Sign in to Nenapu'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    for (final label in ['Photos', 'Albums']) {
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('tapping a tab switches section', (t) async {
    final container = await _pump(t, signedIn: true);
    await t.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Albums'),
      ),
    );
    await t.pumpAndSettle();
    final GoRouter router = container.read(routerProvider);
    expect(router.state.uri.path, Routes.albums);
  });

  testWidgets('signed-in user is kept away from sign-in', (t) async {
    final container = await _pump(t, signedIn: true);
    container.read(routerProvider).go(Routes.signIn);
    await t.pumpAndSettle();
    expect(find.text('Sign in to Nenapu'), findsNothing);
  });
}
