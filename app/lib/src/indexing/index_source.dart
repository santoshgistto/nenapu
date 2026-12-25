import 'dart:typed_data';

import 'package:nenapu_media/nenapu_media.dart';

import '../api/nenapu_client.dart';
import '../backup/backup_store.dart';
import '../library/asset.dart';

/// The picture is only on the server, and downloads are waiting for
/// Wi-Fi.
class IndexSourceWaitingForWifi implements Exception {
  const IndexSourceWaitingForWifi();

  @override
  String toString() => 'Waiting for Wi-Fi to fetch the picture.';
}

/// Finds the picture to index for an asset.
abstract class IndexSource {
  /// A small JPEG of [asset], or null when no copy of it can be read
  /// anywhere.
  ///
  /// Throws [IndexSourceWaitingForWifi] when the only copy is on the
  /// server and it may not be downloaded right now. Any other error
  /// means the server could not be reached.
  Future<Uint8List?> jpegFor(Asset asset);
}

/// Reads the phone's own copy when the photo was backed up from this
/// phone and is still on it, and the server's small copy otherwise.
class DefaultIndexSource implements IndexSource {
  DefaultIndexSource({
    required this.client,
    required this.backupStore,
    required this.library,
    required this.mayDownload,
    this.longEdge = indexEdge,
  });

  /// The copy the search index needs. The server keeps one of this size;
  /// for anything larger its whole preview is used.
  static const indexEdge = 448;

  final NenapuClient client;
  final BackupStore backupStore;
  final LocalLibrary library;

  /// Whether pictures may be downloaded now (on Wi-Fi, or the user
  /// allows mobile data).
  final bool Function() mayDownload;

  /// How large a copy to ask the phone for.
  final int longEdge;

  @override
  Future<Uint8List?> jpegFor(Asset asset) async {
    final localId = await backupStore.localIdForSha(asset.sha256);
    if (localId != null) {
      final bytes = await library.rendition(localId, longEdge: longEdge);
      if (bytes != null && bytes.isNotEmpty) return bytes;
    }
    if (!asset.hasPreview) return null;
    if (!mayDownload()) throw const IndexSourceWaitingForWifi();
    try {
      return await client.download(
        (token) => longEdge <= indexEdge
            ? client.indexUrl(asset, token)
            : client.previewUrl(asset, token),
      );
    } on FileUnavailable {
      return null;
    }
  }
}
