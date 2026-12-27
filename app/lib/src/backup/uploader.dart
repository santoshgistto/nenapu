import 'dart:io';

import 'package:nenapu_media/nenapu_media.dart' show TakenFrom;

import '../library/asset.dart';

/// Everything needed to send one item to the server.
class UploadJob {
  const UploadJob({
    required this.localId,
    required this.ownerId,
    required this.sha256,
    required this.kind,
    required this.takenAt,
    required this.width,
    required this.height,
    required this.duration,
    required this.lat,
    required this.lon,
    required this.original,
    required this.preview,
    this.takenFrom,
  });

  final String localId;
  final String ownerId;
  final String sha256;
  final AssetKind kind;
  final DateTime? takenAt;

  /// Where [takenAt] comes from, when that is known.
  final TakenFrom? takenFrom;
  final int width;
  final int height;
  final Duration duration;
  final double lat;
  final double lon;
  final File original;

  /// JPEG bytes, or null when no preview could be made.
  final List<int>? preview;
}

/// How an upload ended.
sealed class UploadResult {
  const UploadResult();
}

/// The server stored it.
class UploadCreated extends UploadResult {
  const UploadCreated(this.remoteId);

  final String remoteId;
}

/// The server already had this exact file.
class UploadDuplicate extends UploadResult {
  const UploadDuplicate();
}

/// The session is no longer valid.
class UploadUnauthorized extends UploadResult {
  const UploadUnauthorized();
}

/// It did not get through, but trying again may work.
class UploadRetryable extends UploadResult {
  const UploadRetryable(this.reason);

  final String reason;
}

/// The server has no room left for any file.
class UploadServerFull extends UploadResult {
  const UploadServerFull();
}

/// The server will not take this file; trying again will not help.
class UploadRejected extends UploadResult {
  const UploadRejected(this.reason);

  final String reason;
}

/// Sends items to the server.
abstract class Uploader {
  Future<UploadResult> upload(UploadJob job);
}
