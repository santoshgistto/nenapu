import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/albums/album_repository.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:pocketbase/pocketbase.dart';

import '../fake_server.dart';

AlbumRepository _repo(FakeServer server) => AlbumRepository(
  NenapuClient(
    'https://photos.example.com',
    authStore: AuthStore()
      ..save(FakeServer.token, RecordModel.fromJson({'id': FakeServer.userId})),
    httpClientFactory: server.client,
  ),
  FakeServer.userId,
);

void main() {
  test('list returns albums newest first, with their cover', () async {
    final server = FakeServer()..assets.add(FakeServer.assetJson('a1'));
    server.addAlbum('Older');
    server.addAlbum('Newer', cover: 'a1');

    final albums = await _repo(server).list();

    expect(albums.map((a) => a.name), ['Newer', 'Older']);
    expect(albums.first.cover?.id, 'a1');
    expect(albums.last.cover, isNull);
  });

  test('create posts the personal space, the name and the creator', () async {
    final server = FakeServer();
    final album = await _repo(server).create('  Goa 2026  ');

    expect(album.name, 'Goa 2026');
    final post = server.requests.lastWhere((r) => r.method == 'POST');
    expect(jsonDecode(post.body), {
      'space': FakeServer.personalSpaceId,
      'name': 'Goa 2026',
      'created_by': FakeServer.userId,
    });
  });

  test('rename and delete', () async {
    final server = FakeServer();
    final id = server.addAlbum('Trip')['id'] as String;
    final repo = _repo(server);

    final renamed = await repo.rename(id, 'Goa');
    expect(renamed.name, 'Goa');
    expect(server.albums.single['name'], 'Goa');

    await repo.delete(id);
    expect(server.albums, isEmpty);
  });

  test("assets returns the album's photos, newest first", () async {
    final server = FakeServer()
      ..assets.addAll([
        FakeServer.assetJson('old', takenAt: '2020-01-01 10:00:00.000Z'),
        FakeServer.assetJson('new', takenAt: '2026-01-01 10:00:00.000Z'),
        FakeServer.assetJson('other'),
      ]);
    final id = server.addAlbum('Trip')['id'] as String;
    server
      ..addToAlbum(id, 'old')
      ..addToAlbum(id, 'new');

    // A second album, to prove the listing is filtered to one.
    final other = server.addAlbum('Other')['id'] as String;
    server.addToAlbum(other, 'other');

    final assets = await _repo(server).assets(id);
    expect(assets.map((a) => a.id), ['new', 'old']);
  });

  test(
    'add skips photos already in the album and reports how many were added',
    () async {
      final server = FakeServer()
        ..assets.addAll([
          FakeServer.assetJson('a1'),
          FakeServer.assetJson('a2'),
        ]);
      final id = server.addAlbum('Trip')['id'] as String;
      server.addToAlbum(id, 'a1');

      final added = await _repo(server).add(id, ['a1', 'a2']);

      expect(added, 1);
      expect(server.albumAssets.map((l) => l['asset']), ['a1', 'a2']);
    },
  );

  test(
    'the first photo added becomes the cover; later ones do not replace it',
    () async {
      final server = FakeServer()
        ..assets.addAll([
          FakeServer.assetJson('a1'),
          FakeServer.assetJson('a2'),
        ]);
      final id = server.addAlbum('Trip')['id'] as String;
      final repo = _repo(server);

      await repo.add(id, ['a1']);
      expect(server.albums.single['cover'], 'a1');

      await repo.add(id, ['a2']);
      expect(server.albums.single['cover'], 'a1');
    },
  );

  test(
    'remove takes the photo out and clears the cover if it was the cover',
    () async {
      final server = FakeServer()
        ..assets.addAll([
          FakeServer.assetJson('a1'),
          FakeServer.assetJson('a2'),
        ]);
      final id = server.addAlbum('Trip', cover: 'a1')['id'] as String;
      server
        ..addToAlbum(id, 'a1')
        ..addToAlbum(id, 'a2');

      await _repo(server).remove(id, 'a1');

      expect(server.albumAssets.map((l) => l['asset']), ['a2']);
      expect(server.albums.single['cover'], '');
      expect(server.assets, hasLength(2), reason: 'the photo itself is kept');
    },
  );
}
