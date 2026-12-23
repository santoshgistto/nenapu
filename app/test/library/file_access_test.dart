import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:nenapu/src/library/asset_picture.dart';
import 'package:pocketbase/pocketbase.dart';

import '../fake_server.dart';

NenapuClient _client(FakeServer server) {
  final store = AuthStore()
    ..save(FakeServer.token, RecordModel.fromJson({'id': FakeServer.userId}));
  return NenapuClient(
    'https://photos.example.com',
    authStore: store,
    httpClientFactory: server.client,
    now: () => server.now,
  );
}

Asset _asset(String id, {String preview = 'preview_abc.jpg'}) =>
    Asset.fromRecord(
      RecordModel.fromJson(FakeServer.assetJson(id, preview: preview)),
    );

void main() {
  test('a valid file token is reused', () async {
    final server = FakeServer();
    final client = _client(server);

    final first = await client.fileTokens.token();
    server.now = server.now.add(const Duration(seconds: 100));
    final second = await client.fileTokens.token();

    expect(second, first);
    expect(server.tokensIssued, 1);
  });

  test('a token within 30 seconds of expiry is replaced', () async {
    final server = FakeServer();
    final client = _client(server);

    final first = await client.fileTokens.token();
    server.now = server.now.add(const Duration(seconds: 151));
    final second = await client.fileTokens.token();

    expect(second, isNot(first));
    expect(server.tokensIssued, 2);
  });

  test('simultaneous callers share one token request', () async {
    final server = FakeServer();
    final client = _client(server);

    final tokens = await Future.wait([
      client.fileTokens.token(),
      client.fileTokens.token(),
      client.fileTokens.token(),
    ]);

    expect(tokens.toSet(), hasLength(1));
    expect(server.tokensIssued, 1);
  });

  test('file addresses', () {
    final client = _client(FakeServer());
    final asset = _asset('a1');

    expect(
      client.thumbUrl(asset, 'T').toString(),
      'https://photos.example.com/api/files/assets/a1/preview_abc.jpg?thumb=300x300&token=T',
    );
    expect(
      client.previewUrl(asset, 'T').toString(),
      'https://photos.example.com/api/files/assets/a1/preview_abc.jpg?token=T',
    );
    expect(
      client.originalUrl(asset, 'T').toString(),
      'https://photos.example.com/api/files/assets/a1/original_a1.jpg?token=T',
    );
  });

  test('download fetches bytes with a token', () async {
    final server = FakeServer()..fileBytes = const [9, 8, 7];
    final client = _client(server);
    final bytes = await client.download(
      (token) => client.thumbUrl(_asset('a1'), token),
    );
    expect(bytes, [9, 8, 7]);
  });

  test(
    'download retries once with a fresh token when the first is refused',
    () async {
      final server = FakeServer();
      final client = _client(server);
      final asset = _asset('a1');
      await client.fileTokens.token();

      // The server forgets the token the client is holding.
      server.tokensIssued = 10;
      final other = _client(server);
      await other.fileTokens.token();

      final bytes = await client.download(
        (token) => client.thumbUrl(asset, token),
      );
      expect(bytes, server.fileBytes);
    },
  );

  test('image providers are equal per asset and size, whatever the token', () {
    final client = _client(FakeServer());
    final a = AssetImageProvider(client, _asset('a1'), AssetImageSize.thumb);
    final b = AssetImageProvider(client, _asset('a1'), AssetImageSize.thumb);
    final c = AssetImageProvider(client, _asset('a1'), AssetImageSize.preview);
    final d = AssetImageProvider(client, _asset('a2'), AssetImageSize.thumb);

    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(c));
    expect(a, isNot(d));
  });

  testWidgets(
    'an asset with no preview shows a placeholder, not a broken image',
    (t) async {
      final server = FakeServer();
      await t.pumpWidget(
        MaterialApp(
          home: AssetPicture(
            client: _client(server),
            asset: _asset('a1', preview: ''),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
      expect(server.requests, isEmpty);
    },
  );

  testWidgets('a failed load shows the placeholder', (t) async {
    final server = FakeServer()..reachable = false;
    await t.pumpWidget(
      MaterialApp(
        home: AssetPicture(client: _client(server), asset: _asset('a1')),
      ),
    );
    await t.pumpAndSettle();

    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
  });
}
