import 'dart:async';
import 'dart:typed_data';

import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:pocketbase/pocketbase.dart';

import '../api/nenapu_client.dart';
import '../library/asset.dart';
import 'index_source.dart';
import 'pending_photos.dart';

export 'pending_photos.dart' show IndexProgress;

/// Gives every photo of one account a vector, so it can be found by
/// describing it: reads a small copy of the picture, runs the model on
/// the phone, and stores the result on the server.
class Indexer implements PhotoScan {
  Indexer({
    required this.client,
    required String ownerId,
    required this.source,
    required this.embedder,
    this._prepare = imageInput,
    int pageSize = 200,
    Set<String>? givenUp,
  }) : _photos = PendingPhotos(
         client: client,
         ownerId: ownerId,
         filter: 'index_state = "pending"',
         pageSize: pageSize,
         givenUp: givenUp,
       );

  final NenapuClient client;
  final IndexSource source;
  final Embedder embedder;
  final FutureOr<Float32List> Function(Uint8List jpeg) _prepare;
  final PendingPhotos _photos;

  @override
  void stop() => _photos.stop();

  /// Works through the account's photos that have no vector yet.
  @override
  Future<IndexProgress> run({
    void Function(IndexProgress progress)? onProgress,
  }) => _photos.run(_index, onProgress: onProgress);

  Future<PhotoOutcome> _index(Asset asset) async {
    final Uint8List? jpeg;
    try {
      jpeg = await source.jpegFor(asset);
    } on IndexSourceWaitingForWifi {
      return PhotoOutcome.waiting;
    }
    if (jpeg == null) return PhotoOutcome.skipped;

    final Float32List input;
    try {
      input = await _prepare(jpeg);
    } on Object {
      // Not a picture the phone can decode. However it fails, it is
      // this one file's problem, not a reason to stop.
      return PhotoOutcome.skipped;
    }
    final vector = await embedder.image(input);

    try {
      await client.guard(
        () => client.pb
            .collection('embeddings')
            .create(
              body: {
                'asset': asset.id,
                'model_id': ModelCatalog.modelId,
                'vector': encodeVector(vector),
              },
            ),
      );
      return PhotoOutcome.done;
    } on ClientException catch (e) {
      // Status 0 is no answer at all: stop rather than skip everything.
      if (e.statusCode == 0 || e.statusCode >= 500) rethrow;
      // Another device stored this photo's vector first: it is indexed.
      if (_isDuplicate(e)) return PhotoOutcome.done;
      // Refused for this photo, most likely deleted a moment ago.
      return PhotoOutcome.skipped;
    }
  }
}

bool _isDuplicate(ClientException e) {
  final data = e.response['data'];
  if (data is! Map) return false;
  return data.values.any(
    (field) => field is Map && field['code'] == 'validation_not_unique',
  );
}
