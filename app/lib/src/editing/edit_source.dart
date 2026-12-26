import 'dart:io';
import 'dart:typed_data';

import 'package:nenapu_media/nenapu_media.dart';

import '../api/nenapu_client.dart';
import '../backup/backup_engine.dart' show hashFile;
import '../backup/backup_store.dart';
import '../library/asset.dart';

/// The photo to edit, at full size.
class EditSource {
  const EditSource({required this.bytes, required this.onThisPhone});

  final Uint8List bytes;

  /// Whether the original is still in this phone's gallery.
  final bool onThisPhone;
}

/// Finds the original of [asset]: the phone's own file when it is still
/// there, and the server's otherwise.
///
/// Throws when neither can be read.
Future<EditSource> loadEditSource({
  required Asset asset,
  required NenapuClient client,
  required BackupStore store,
  required LocalLibrary library,
}) async {
  final localId = await store.localIdForSha(asset.sha256);
  if (localId != null) {
    try {
      final file = await library.original(localId);
      // Another app may have changed it since it was backed up.
      try {
        if (await hashFile(file) == asset.sha256) {
          return EditSource(bytes: await file.readAsBytes(), onThisPhone: true);
        }
      } finally {
        await library.release(file);
      }
    } on OriginalUnavailable {
      // No longer on the phone.
    } on FileSystemException {
      // Gone between finding it and reading it.
    }
  }
  return EditSource(
    bytes: await client.download((token) => client.originalUrl(asset, token)),
    onThisPhone: false,
  );
}
