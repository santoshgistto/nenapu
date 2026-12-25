import 'dart:typed_data';

import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:pocketbase/pocketbase.dart';

import '../api/nenapu_client.dart';
import '../indexing/index_source.dart';
import '../indexing/pending_photos.dart';
import '../library/asset.dart';

/// Looks for faces in every photo of one account, and sends what it
/// finds to the server, which groups them.
class FaceScanner implements PhotoScan {
  FaceScanner({
    required this.client,
    required String ownerId,
    required this.source,
    required this.reader,
    Set<String>? givenUp,
  }) : _photos = PendingPhotos(
         client: client,
         ownerId: ownerId,
         filter: '$photos && face_state != "done"',
         givenUp: givenUp,
       );

  /// Which assets are looked at, and which of them have been, in
  /// PocketBase's filter language.
  static const photos = 'kind = "photo"';
  static const finished = 'face_state = "done"';

  final NenapuClient client;
  final IndexSource source;
  final FaceReader reader;
  final PendingPhotos _photos;

  /// Photos in a row that the model failed on.
  int _failures = 0;
  static const _maxFailures = 10;

  @override
  void stop() => _photos.stop();

  @override
  Future<IndexProgress> run({
    void Function(IndexProgress progress)? onProgress,
  }) => _photos.run(_look, onProgress: onProgress);

  Future<PhotoOutcome> _look(Asset asset) async {
    final Uint8List? picture;
    try {
      picture = await source.jpegFor(asset);
    } on IndexSourceWaitingForWifi {
      return PhotoOutcome.waiting;
    }
    if (picture == null) return PhotoOutcome.skipped;

    final List<FoundFace> faces;
    try {
      faces = await reader.read(picture);
    } on NotAPicture {
      return PhotoOutcome.skipped;
    } on Object {
      // One odd photo must not stop all the others behind it. When it
      // keeps happening it is the model, not the photo.
      if (++_failures >= _maxFailures) rethrow;
      return PhotoOutcome.skipped;
    }
    _failures = 0;
    // Turned off meanwhile: what was seen is not sent.
    if (_photos.stopped) return PhotoOutcome.waiting;

    try {
      await client.guard(
        () => client.pb.send<void>(
          '/api/nenapu/faces',
          method: 'POST',
          body: {
            'asset': asset.id,
            'model_id': ModelCatalog.faceModelId,
            'faces': [
              for (final face in faces)
                {
                  'box': [
                    face.box.left,
                    face.box.top,
                    face.box.width,
                    face.box.height,
                  ],
                  'pixels': face.pixels,
                  'score': face.score,
                  'vector': encodeVector(face.vector, length: faceVectorLength),
                },
            ],
          },
        ),
      );
      return PhotoOutcome.done;
    } on ClientException catch (e) {
      // Status 0 is no answer at all: stop rather than skip everything.
      if (e.statusCode == 0 || e.statusCode >= 500) rethrow;
      // Refused for this photo, most likely deleted a moment ago.
      return PhotoOutcome.skipped;
    }
  }
}
