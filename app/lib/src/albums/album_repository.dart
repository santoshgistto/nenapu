import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../library/asset.dart';
import 'album.dart';

/// Reads and changes the signed-in account's albums.
class AlbumRepository {
  AlbumRepository(this._client, this._userId);

  final NenapuClient _client;
  final String _userId;
  String? _personalSpaceId;

  PocketBase get _pb => _client.pb;

  /// All albums, newest first.
  Future<List<Album>> list() => _client.guard(() async {
    final records = await _pb
        .collection('albums')
        .getFullList(sort: '-created', expand: 'cover');
    return records.map(Album.fromRecord).toList();
  });

  /// How many photos and videos the album holds.
  Future<int> count(String albumId) => _client.guard(() async {
    final page = await _pb
        .collection('album_assets')
        .getList(
          perPage: 1,
          filter: _pb.filter('album = {:album}', {'album': albumId}),
        );
    return page.totalItems;
  });

  Future<Album> get(String id) => _client.guard(
    () async => Album.fromRecord(
      await _pb.collection('albums').getOne(id, expand: 'cover'),
    ),
  );

  /// Creates an album in the account's personal space.
  Future<Album> create(String name) => _client.guard(() async {
    final record = await _pb
        .collection('albums')
        .create(
          body: {
            'space': await _personalSpace(),
            'name': name.trim(),
            'created_by': _userId,
          },
        );
    return Album.fromRecord(record);
  });

  Future<Album> rename(String id, String name) => _client.guard(() async {
    final record = await _pb
        .collection('albums')
        .update(id, body: {'name': name.trim()}, expand: 'cover');
    return Album.fromRecord(record);
  });

  /// Deletes the album. Its photos stay in the library.
  Future<void> delete(String id) =>
      _client.guard(() => _pb.collection('albums').delete(id));

  /// The album's photos and videos, newest first.
  Future<List<Asset>> assets(String albumId) => _client.guard(() async {
    final links = await _pb
        .collection('album_assets')
        .getFullList(
          filter: _pb.filter('album = {:album}', {'album': albumId}),
          expand: 'asset',
        );
    final assets = <Asset>[
      for (final link in links)
        if (link.get<RecordModel?>('expand.asset') case final record?
            when record.id.isNotEmpty)
          Asset.fromRecord(record),
    ];
    return assets..sort((a, b) => b.sortDate.compareTo(a.sortDate));
  });

  /// Adds [assetIds] to the album and returns how many were new to it.
  ///
  /// The first photo ever added becomes the album's cover.
  Future<int> add(String albumId, List<String> assetIds) =>
      _client.guard(() async {
        final added = <String>[];
        for (final assetId in assetIds) {
          try {
            await _pb
                .collection('album_assets')
                .create(body: {'album': albumId, 'asset': assetId});
            added.add(assetId);
          } on ClientException catch (e) {
            // 400 means it is already in the album, which is fine.
            if (e.statusCode != 400) rethrow;
          }
        }
        if (added.isNotEmpty) {
          final album = await _pb.collection('albums').getOne(albumId);
          if (album.getStringValue('cover').isEmpty) {
            await _pb
                .collection('albums')
                .update(albumId, body: {'cover': added.first});
          }
        }
        return added.length;
      });

  /// Takes a photo out of the album. The photo itself is kept.
  Future<void> remove(String albumId, String assetId) =>
      _client.guard(() async {
        final links = await _pb
            .collection('album_assets')
            .getFullList(
              filter: _pb.filter('album = {:album} && asset = {:asset}', {
                'album': albumId,
                'asset': assetId,
              }),
            );
        for (final link in links) {
          await _pb.collection('album_assets').delete(link.id);
        }
        final album = await _pb.collection('albums').getOne(albumId);
        if (album.getStringValue('cover') == assetId) {
          await _pb.collection('albums').update(albumId, body: {'cover': ''});
        }
      });

  Future<String> _personalSpace() async {
    final known = _personalSpaceId;
    if (known != null) return known;
    final spaces = await _pb
        .collection('spaces')
        .getFullList(filter: "kind = 'personal'");
    return _personalSpaceId = spaces.first.id;
  }
}

/// Only read while signed in.
final albumRepositoryProvider = Provider<AlbumRepository>((ref) {
  final auth = ref.watch(authControllerProvider) as SignedIn;
  return AlbumRepository(ref.watch(nenapuClientProvider)!, auth.userId);
});
