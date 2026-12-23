import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:nenapu/src/library/asset_repository.dart';
import 'package:pocketbase/pocketbase.dart';

import '../fake_server.dart';

NenapuClient _client(FakeServer server, {void Function()? onUnauthorized}) {
  final store = AuthStore()
    ..save(FakeServer.token, RecordModel.fromJson({'id': FakeServer.userId}));
  return NenapuClient(
    'https://photos.example.com',
    authStore: store,
    httpClientFactory: server.client,
    onUnauthorized: onUnauthorized,
  );
}

void main() {
  test('list asks for newest first and the given page', () async {
    final server = FakeServer()
      ..assets.addAll([
        for (var i = 0; i < 5; i++) FakeServer.assetJson('a$i'),
      ]);
    final repo = AssetRepository(_client(server));

    final page = await repo.list(page: 2, perPage: 2);

    final query = server.requests.last.url.queryParameters;
    expect(query['sort'], '-taken_at,-created');
    expect(query['page'], '2');
    expect(query['perPage'], '2');
    expect(page.items.map((a) => a.id), ['a2', 'a3']);
    expect(page.hasMore, isTrue);
  });

  test('the last page reports no more', () async {
    final server = FakeServer()
      ..assets.addAll([
        for (var i = 0; i < 3; i++) FakeServer.assetJson('a$i'),
      ]);
    final page = await AssetRepository(_client(server))
        .list(page: 2, perPage: 2);
    expect(page.items.map((a) => a.id), ['a2']);
    expect(page.hasMore, isFalse);
  });

  test('an empty library is an empty page with no more', () async {
    final page = await AssetRepository(_client(FakeServer())).list();
    expect(page.items, isEmpty);
    expect(page.hasMore, isFalse);
  });

  test('get returns one asset', () async {
    final server = FakeServer()..assets.add(FakeServer.assetJson('a1'));
    final asset = await AssetRepository(_client(server)).get('a1');
    expect(asset, isA<Asset>());
    expect(asset.id, 'a1');
  });

  test('delete removes the asset from the server', () async {
    final server = FakeServer()..assets.add(FakeServer.assetJson('a1'));
    await AssetRepository(_client(server)).delete('a1');
    expect(server.assets, isEmpty);
  });

  test('an expired session surfaces as Unauthorized and notifies', () async {
    var notified = 0;
    final server = FakeServer()..sessionExpired = true;
    final repo = AssetRepository(
      _client(server, onUnauthorized: () => notified++),
    );

    await expectLater(repo.list(), throwsA(isA<Unauthorized>()));
    expect(notified, 1);
  });
}
