import 'package:pocketbase/pocketbase.dart';

import '../library/asset.dart';

/// A named collection of photos and videos.
class Album {
  const Album({required this.id, required this.name, required this.cover});

  /// Builds an album from a record fetched with `expand=cover`.
  factory Album.fromRecord(RecordModel record) {
    final cover = record.get<RecordModel?>('expand.cover');
    return Album(
      id: record.id,
      name: record.getStringValue('name'),
      cover: cover == null || cover.id.isEmpty ? null : Asset.fromRecord(cover),
    );
  }

  final String id;
  final String name;

  /// The photo shown for the album, if it has one.
  final Asset? cover;
}
