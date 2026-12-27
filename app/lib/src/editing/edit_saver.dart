import 'dart:io';
import 'dart:typed_data';

import 'package:nenapu_media/nenapu_media.dart';
import 'package:path/path.dart' as p;

import '../api/nenapu_client.dart';
import '../backup/backup_engine.dart' show hashFile;
import '../backup/backup_store.dart';
import '../backup/uploader.dart';
import '../library/asset.dart';

/// How saving an edit ended.
sealed class EditOutcome {
  const EditOutcome();
}

/// It is on the server.
class EditSaved extends EditOutcome {
  const EditSaved({required this.remoteId, required this.phoneCopyFailed});

  /// The new asset's id, or null when it could not be found out.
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
    required this.store,
    required this.exists,
    required this.restore,
    required this.workDir,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Uploader uploader;
  final String ownerId;
  final LocalLibrary library;

  /// The backup queue, told about copies that need no backup.
  final BackupStore store;

  /// Asks the server for a file the account may already hold.
  final Future<ExistsResult> Function(String sha256) exists;

  /// Takes a photo out of the trash. Throws when that fails.
  final Future<void> Function(String id) restore;

  /// Where the file is kept while it is being sent.
  final Directory workDir;

  final DateTime Function() _now;

  /// Named once, so trying again sends the same file name.
  late final String _filename = _name(_now());

  /// The edits that are already in the phone's gallery: their ids
  /// there, by fingerprint.
  final _onPhone = <String, String>{};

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
    // A guess written into the file would pass for the camera's date.
    final certain = switch (asset.takenFrom) {
      TakenFrom.file || TakenFrom.added => false,
      _ => true,
    };
    final photo = withPhotoDetails(
      jpeg,
      takenAt: certain ? asset.takenAt : null,
      lat: asset.lat,
      lon: asset.lon,
    );
    final dir = await workDir.createTemp('nenapu-edit');
    try {
      final file = File(p.join(dir.path, _filename));
      await file.writeAsBytes(photo, flush: true);
      final sha = await hashFile(file);

      if (toPhone && !_onPhone.containsKey(sha)) {
        try {
          _onPhone[sha] = await library.savePhoto(
            photo,
            filename: _filename,
            takenAt: certain ? asset.sortDate : null,
          );
        } on GallerySaveFailed {
          // The server copy matters more; the caller is told.
        }
      }
      final localId = _onPhone[sha];

      final preview = await previewOfPhoto(photo);
      final result = await uploader.upload(
        UploadJob(
          localId: '',
          ownerId: ownerId,
          sha256: sha,
          kind: AssetKind.photo,
          // Keeps the copy beside its original in the timeline.
          takenAt: asset.sortDate,
          takenFrom: asset.takenFrom,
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
        UploadCreated(:final remoteId) => await _stored(
          sha,
          remoteId,
          localId: localId,
          toPhone: toPhone,
        ),
        UploadDuplicate() => await _known(
          sha,
          localId: localId,
          toPhone: toPhone,
        ),
        UploadUnauthorized() => const EditNotSaved(
          'Your session has ended. Sign in again to save to Nenapu.',
        ),
        UploadServerFull() => const EditNotSaved(
          'Your server has no room left.',
        ),
        UploadRejected(:final reason) => EditNotSaved(reason),
        UploadRetryable() => _failed(localId),
      };
    } finally {
      await dir.delete(recursive: true);
    }
  }

  static EditNotSaved _failed(String? localId) => EditNotSaved(
    localId != null
        ? 'Saved to this phone, but not to Nenapu. Try again.'
        : "Couldn't save to Nenapu. Your edits are still here. Try again.",
  );

  Future<EditOutcome> _known(
    String sha, {
    required String? localId,
    required bool toPhone,
  }) async {
    final String? id;
    try {
      id = await _idOf(sha);
    } on Object {
      return _failed(localId);
    }
    return _stored(sha, id, localId: localId, toPhone: toPhone);
  }

  /// Marks the phone's copy as backed up. Otherwise backup would take
  /// it for a new photo, and send it again after it has been deleted
  /// from Nenapu.
  Future<EditSaved> _stored(
    String sha,
    String? remoteId, {
    required String? localId,
    required bool toPhone,
  }) async {
    if (localId != null) {
      try {
        await store.addPending([localId]);
        await store.update(
          BackupItem(
            localId: localId,
            sha256: sha,
            state: BackupState.done,
            remoteId: remoteId,
            looked: Looked.all,
          ),
        );
      } on Object {
        // Backup will ask the server about it instead.
      }
    }
    return EditSaved(
      remoteId: remoteId,
      phoneCopyFailed: toPhone && localId == null,
    );
  }

  /// The server already had this very file. Returns its id, or null when
  /// it could not be found out. When it is in the trash, somebody who
  /// saves it again wants it back.
  Future<String?> _idOf(String sha) async {
    final ExistsResult known;
    try {
      known = await exists(sha).timeout(const Duration(seconds: 15));
    } on Object {
      return null;
    }
    if (!known.exists) return null;
    if (known.trashed) await restore(known.id);
    return known.id;
  }
}

String _name(DateTime at) {
  String two(int value) => value.toString().padLeft(2, '0');
  return 'nenapu_edit_${at.year}${two(at.month)}${two(at.day)}_'
      '${two(at.hour)}${two(at.minute)}${two(at.second)}.jpg';
}
