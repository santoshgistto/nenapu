import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:nenapu/src/library/asset_picture.dart';
import 'package:pocketbase/pocketbase.dart';

import '../fake_server.dart';

NenapuClient _client(FakeServer server) => NenapuClient(
  'https://photos.example.com',
  authStore: AuthStore()
    ..save(FakeServer.token, RecordModel.fromJson({'id': FakeServer.userId})),
  httpClientFactory: server.client,
);

Asset _asset(String id, {String preview = 'preview_abc.jpg'}) =>
    Asset.fromRecord(
      RecordModel.fromJson(FakeServer.assetJson(id, preview: preview)),
    );

void main() {
  test('the cache key names the asset and size, never the token', () {
    final client = _client(FakeServer());
    final thumb = assetCacheKey(client, _asset('a1'), AssetImageSize.thumb);

    expect(thumb, assetCacheKey(client, _asset('a1'), AssetImageSize.thumb));
    expect(
      thumb,
      isNot(assetCacheKey(client, _asset('a1'), AssetImageSize.preview)),
    );
    expect(
      thumb,
      isNot(assetCacheKey(client, _asset('a2'), AssetImageSize.thumb)),
    );
    expect(thumb, isNot(contains('token')));
    expect(thumb, contains('a1'));
  });

  test('a replaced preview file gets a new cache key', () {
    final client = _client(FakeServer());
    expect(
      assetCacheKey(
        client,
        _asset('a1', preview: 'one.jpg'),
        AssetImageSize.thumb,
      ),
      isNot(
        assetCacheKey(
          client,
          _asset('a1', preview: 'two.jpg'),
          AssetImageSize.thumb,
        ),
      ),
    );
  });

  test('the cached image address carries the token and the right size', () {
    final client = _client(FakeServer());
    expect(
      assetImageUrl(client, _asset('a1'), AssetImageSize.thumb, 'T'),
      'https://photos.example.com/api/files/assets/a1/preview_abc.jpg?thumb=300x300&token=T',
    );
    expect(
      assetImageUrl(client, _asset('a1'), AssetImageSize.preview, 'T'),
      'https://photos.example.com/api/files/assets/a1/preview_abc.jpg?token=T',
    );
  });

  Future<List<String>> pump(
    WidgetTester t,
    FakeServer server,
    Asset asset, {
    Widget? fallback,
    AssetImageSize size = AssetImageSize.thumb,
  }) async {
    final tokens = <String>[];
    final client = _client(server);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          assetImageBuilderProvider.overrideWithValue((
            client,
            asset,
            size,
            token,
          ) {
            tokens.add(token);
            return AssetImageProvider(client, asset, size);
          }),
        ],
        child: MaterialApp(
          home: AssetPicture(
            client: client,
            asset: asset,
            size: size,
            fallback: fallback,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return tokens;
  }

  testWidgets(
    'an asset with no preview shows the placeholder without any request',
    (t) async {
      final server = FakeServer();
      final tokens = await pump(t, server, _asset('a1', preview: ''));

      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
      expect(tokens, isEmpty);
      expect(server.requests, isEmpty);
    },
  );

  testWidgets('a custom fallback replaces the placeholder', (t) async {
    await pump(
      t,
      FakeServer(),
      _asset('a1', preview: ''),
      fallback: const ColoredBox(key: ValueKey('dark'), color: Colors.black),
    );

    expect(find.byKey(const ValueKey('dark')), findsOneWidget);
    expect(find.byIcon(Icons.image_outlined), findsNothing);
  });

  testWidgets(
    'a failed load is retried once with a fresh token, then gives up',
    (t) async {
      // The fake server's bytes are not a real image, so every load fails.
      final tokens = await pump(t, FakeServer(), _asset('a1'));

      expect(tokens, hasLength(2));
      expect(tokens[0], isNot(tokens[1]));
      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
    },
  );

  testWidgets('an unreachable server shows the placeholder', (t) async {
    await pump(t, FakeServer(reachable: false), _asset('a1'));
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
  });
}
