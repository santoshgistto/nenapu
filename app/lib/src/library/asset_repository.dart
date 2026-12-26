import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart';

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

/// How many photos and videos a month holds.
class PhotoMonth {
  const PhotoMonth({
    required this.year,
    required this.month,
    required this.count,
    required this.cover,
  });

  final int year;
  final int month;
  final int count;

  /// The newest of them.
  final Asset cover;
}

/// Reads and deletes the signed-in account's photos and videos.
class AssetRepository {
  AssetRepository(this._client);

  final NenapuClient _client;

  /// With [before], only what was taken before then. Photos without a
  /// date go by when they were uploaded, as they do in the timeline.
  Future<AssetPage> list({int page = 1, int perPage = 200, DateTime? before}) =>
      _client.guard(() async {
        final result = await _client.pb
            .collection('assets')
            .getList(
              page: page,
              perPage: perPage,
              sort: '-taken_at,-created',
              filter: before == null
                  ? null
                  : _client.pb.filter(
                      '(taken_at != {:none} && taken_at < {:before}) || '
                      '(taken_at = {:none} && created < {:before})',
                      {'none': '', 'before': before.toUtc()},
                    ),
            );
        return AssetPage(
          items: result.items.map(Asset.fromRecord).toList(),
          hasMore: result.page < result.totalPages,
        );
      });

  /// The months there are photos from, newest first, on this device's
  /// clock.
  Future<List<PhotoMonth>> months() => _client.guard(() async {
    final body = await _client.pb.send<Map<String, dynamic>>(
      '/api/nenapu/timeline/months',
      query: {'offset': '${DateTime.now().timeZoneOffset.inMinutes}'},
    );
    return [
      for (final item in body['items'] as List)
        if (item case {
          'month': final String month,
          'count': final int count,
          'cover': final Map<String, dynamic> cover,
        })
          PhotoMonth(
            year: int.parse(month.substring(0, 4)),
            month: int.parse(month.substring(5)),
            count: count,
            cover: Asset.fromRecord(RecordModel.fromJson(cover)),
          ),
    ];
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

  /// Deletes the server's copy: on a server with a trash into it, on an
  /// older one for good. The phone's own gallery is never touched.
  Future<void> delete(String id) =>
      _client.guard(() => _client.pb.collection('assets').delete(id));
}

/// Only read while signed in.
final assetRepositoryProvider = Provider<AssetRepository>(
  (ref) => AssetRepository(ref.watch(nenapuClientProvider)!),
);
