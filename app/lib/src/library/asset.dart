import 'package:nenapu_media/nenapu_media.dart' show AssetKind, TakenFrom;
import 'package:pocketbase/pocketbase.dart';

export 'package:nenapu_media/nenapu_media.dart' show AssetKind;

/// One photo or video stored on the server.
class Asset {
  const Asset({
    required this.id,
    required this.kind,
    required this.takenAt,
    required this.created,
    required this.width,
    required this.height,
    required this.duration,
    required this.lat,
    required this.lon,
    required this.originalFile,
    required this.previewFile,
    this.sha256 = '',
    this.favorite,
    this.trashedAt,
    this.takenFrom,
    DateTime? updated,
  }) : updated = updated ?? created;

  factory Asset.fromRecord(RecordModel record) {
    return Asset(
      id: record.id,
      kind: record.getStringValue('kind') == 'video'
          ? AssetKind.video
          : AssetKind.photo,
      takenAt: _date(record.getStringValue('taken_at')),
      created:
          _date(record.getStringValue('created')) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      width: record.getIntValue('width'),
      height: record.getIntValue('height'),
      duration: Duration(
        milliseconds: (record.getDoubleValue('duration') * 1000).round(),
      ),
      lat: record.getDoubleValue('lat'),
      lon: record.getDoubleValue('lon'),
      originalFile: record.getStringValue('original'),
      previewFile: record.getStringValue('preview'),
      sha256: record.getStringValue('sha256'),
      favorite: record.data.containsKey('favorite')
          ? record.getBoolValue('favorite')
          : null,
      takenFrom: TakenFrom.values
          .asNameMap()[record.getStringValue('taken_from')],
      trashedAt: _date(record.getStringValue('trashed_at')),
      updated: _date(record.getStringValue('updated')),
    );
  }

  final String id;
  final AssetKind kind;

  /// When the photo was taken, if the uploader knew.
  final DateTime? takenAt;

  /// Where [takenAt] comes from; null when nobody has looked, or on an
  /// older server.
  final TakenFrom? takenFrom;

  /// When it reached the server.
  final DateTime created;

  final int width;
  final int height;

  /// Length of a video; zero for photos.
  final Duration duration;

  final double lat;
  final double lon;

  /// File names on the server. [previewFile] is empty when no preview
  /// was uploaded.
  final String originalFile;
  final String previewFile;

  /// Lowercase hex SHA-256 of the original file.
  final String sha256;

  /// Whether it was marked as a favorite when it was loaded; null when
  /// the server is too old to know. Screens ask [FavoriteMarks], which
  /// also knows of later changes.
  final bool? favorite;

  /// When it was put in the trash; null for all others.
  final DateTime? trashedAt;

  /// When its record last changed on the server.
  final DateTime updated;

  /// Where this asset belongs in the timeline.
  DateTime get sortDate => takenAt ?? created;

  /// The server stores "no location" as 0,0.
  bool get hasLocation => lat != 0 || lon != 0;

  bool get hasPreview => previewFile.isNotEmpty;
}

DateTime? _date(String value) =>
    value.isEmpty ? null : DateTime.tryParse(value)?.toUtc();
