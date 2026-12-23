import 'dart:io';
import 'dart:typed_data';

import 'package:nenapu_media/nenapu_media.dart';
import 'package:path/path.dart' as p;

import '../backup/backup_engine.dart' show hashFile;
import '../backup/uploader.dart';
import '../library/asset.dart';

/// How saving an edit ended.
sealed class EditOutcome {
  const EditOutcome();
}

/// It is on the server.
class EditSaved extends EditOutcome {
  const EditSaved({required this.remoteId, required this.phoneCopyFailed});

  /// The new asset's id, or null when the server already had this file.
  final String? remoteId;

  /// Whether a copy for the phone was wanted but could not be made.
  final bool phoneCopyFailed;
}

/// It is not on the server; [message] tells the user why.
class EditNotSaved extends EditOutcome {
  const EditNotSaved(this.message);

  final String message;
}

/// Saves the edits made in one visit to the editor, each as a new
/// photo. Make a new one every time the editor is opened.
class EditSaver {
  EditSaver({
    required this.uploader,
    required this.ownerId,
    required this.library,
    required this.workDir,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Uploader uploader;
  final String ownerId;
  final LocalLibrary library;

  /// Where the file is kept while it is being sent.
  final Directory workDir;

  final DateTime Function() _now;

  /// Named once, so trying again sends the same file name.
  late final String _filename = _name(_now());

  /// Fingerprints of the edits that are already in the phone's gallery.
  final _onPhone = <String>{};

  /// Stores [jpeg], an edited copy of [asset], on the server, and with
  /// [toPhone] in the phone's gallery too.
  ///
  /// The phone comes first, so the edit is not lost if the server
  /// cannot be reached. Saving the same edit again adds no second copy.
  Future<EditOutcome> save({
    required Asset asset,
    required Uint8List jpeg,
    required bool toPhone,
  }) async {
    final photo = withPhotoDetails(
      jpeg,
      takenAt: asset.takenAt,
      lat: asset.lat,
      lon: asset.lon,
    );
    final dir = await workDir.createTemp('nenapu-edit');
    try {
      final file = File(p.join(dir.path, _filename));
      await file.writeAsBytes(photo, flush: true);
      final sha = await hashFile(file);

      if (toPhone && !_onPhone.contains(sha)) {
        try {
          await library.savePhoto(
            photo,
            filename: _filename,
            takenAt: asset.sortDate,
          );
          _onPhone.add(sha);
        } on GallerySaveFailed {
          // The server copy matters more; the caller is told.
        }
      }
      final onPhone = _onPhone.contains(sha);

      final preview = await previewOfPhoto(photo);
      final result = await uploader.upload(
        UploadJob(
          localId: '',
          ownerId: ownerId,
          sha256: sha,
          kind: AssetKind.photo,
          // Keeps the copy beside its original in the timeline.
          takenAt: asset.sortDate,
          width: preview.width,
          height: preview.height,
          duration: Duration.zero,
          lat: asset.lat,
          lon: asset.lon,
          original: file,
          preview: preview.jpeg,
        ),
      );
      return switch (result) {
        UploadCreated(:final remoteId) => EditSaved(
          remoteId: remoteId,
          phoneCopyFailed: toPhone && !onPhone,
        ),
        UploadDuplicate() => EditSaved(
          remoteId: null,
          phoneCopyFailed: toPhone && !onPhone,
        ),
        UploadUnauthorized() => const EditNotSaved(
          'Your session has ended. Sign in again to save to Nenapu.',
        ),
        UploadRejected(:final reason) => EditNotSaved(reason),
        UploadRetryable() => EditNotSaved(
          onPhone ? 'Saved to this phone, but not to Nenapu. Try again.' : "Couldn't save to Nenapu. Your edits are still here. Try again.",
        ),
      };
    } finally {
      await dir.delete(recursive: true);
    }
  }
}

String _name(DateTime at) {
  String two(int value) => value.toString().padLeft(2, '0');
  return 'nenapu_edit_${at.year}${two(at.month)}${two(at.day)}_'
      '${two(at.hour)}${two(at.minute)}${two(at.second)}.jpg';
}
