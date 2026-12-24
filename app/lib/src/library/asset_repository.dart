import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import 'asset.dart';
import 'timeline.dart';

/// One page of the library, newest first.
class AssetPage {
  const AssetPage({required this.items, required this.hasMore});

  final List<Asset> items;
  final bool hasMore;
}

/// Reads and deletes the signed-in account's photos and videos.
class AssetRepository {
  AssetRepository(this._client);

  final NenapuClient _client;

  Future<AssetPage> list({int page = 1, int perPage = 200}) =>
      _client.guard(() async {
        final result = await _client.pb
            .collection('assets')
            .getList(page: page, perPage: perPage, sort: '-taken_at,-created');
        return AssetPage(
          items: result.items.map(Asset.fromRecord).toList(),
          hasMore: result.page < result.totalPages,
        );
      });

  Future<Asset> get(String id) => _client.guard(
    () async =>
        Asset.fromRecord(await _client.pb.collection('assets').getOne(id)),
  );

  /// Every photo marked as a favorite, newest first.
  Future<List<Asset>> favorites() => _client.guard(() async {
    final records = await _client.pb
        .collection('assets')
        .getFullList(filter: 'favorite = true');
    return records.map(Asset.fromRecord).toList()..sort(newestFirst);
  });

  Future<Asset> setFavorite(String id, bool favorite) => _client.guard(
    () async => Asset.fromRecord(
      await _client.pb
          .collection('assets')
          .update(id, body: {'favorite': favorite}),
    ),
  );

  /// Deletes the server's copy. The phone's own gallery is never touched.
  Future<void> delete(String id) =>
      _client.guard(() => _client.pb.collection('assets').delete(id));
}

/// Only read while signed in.
final assetRepositoryProvider = Provider<AssetRepository>(
  (ref) => AssetRepository(ref.watch(nenapuClientProvider)!),
);
