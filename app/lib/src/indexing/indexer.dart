import 'dart:async';
import 'dart:typed_data';

import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:pocketbase/pocketbase.dart';

import '../api/nenapu_client.dart';
import '../library/asset.dart';
import 'index_source.dart';

/// How one run of the indexer went.
class IndexProgress {
  const IndexProgress({
    required this.indexed,
    required this.skipped,
    required this.waiting,
  });

  /// Photos that got a vector in this run.
  final int indexed;

  /// Photos with no readable picture, left out for this session.
  final int skipped;

  /// Photos whose picture is only on the server, waiting for Wi-Fi.
  final int waiting;
}

/// Gives every photo of one account a vector, so it can be found by
/// describing it: reads a small copy of the picture, runs the model on
/// the phone, and stores the result on the server.
class Indexer {
  Indexer({
    required this.client,
    required this.ownerId,
    required this.source,
    required this.embedder,
    this._prepare = imageInput,
    this.pageSize = 200,
  });

  final NenapuClient client;
  final String ownerId;
  final IndexSource source;
  final Embedder embedder;
  final FutureOr<Float32List> Function(Uint8List jpeg) _prepare;
  final int pageSize;

  /// Assets that could not be indexed. They stay pending on the
  /// server, and are not tried again until the app is restarted.
  final _skipped = <String>{};
  bool _stopped = false;

  /// Ends the current run once the photo in hand is finished.
  void stop() => _stopped = true;

  /// Works through the account's photos that have no vector yet,
  /// oldest first.
  ///
  /// Throws when the server cannot be reached or the session has
  /// ended; what was indexed up to then stays indexed.
  Future<IndexProgress> run({
    void Function(IndexProgress progress)? onProgress,
  }) async {
    _stopped = false;
    var indexed = 0;
    var waiting = 0;
    // Seen in this run and still pending on the server: skipped or
    // waiting. They stay at the front of the server's list, so the
    // next unseen photo comes after this many.
    var stillPending = 0;
    final seen = <String>{};
    IndexProgress progress() => IndexProgress(
      indexed: indexed,
      skipped: _skipped.length,
      waiting: waiting,
    );

    var page = 1;
    while (!_stopped) {
      final result = await client.guard(
        () => client.pb
            .collection('assets')
            .getList(
              page: page,
              perPage: pageSize,
              skipTotal: true,
              filter: client.pb.filter(
                'owner = {:owner} && index_state = "pending"',
                {'owner': ownerId},
              ),
              sort: 'created,id',
            ),
      );

      var fresh = 0;
      for (final record in result.items) {
        if (_stopped) break;
        if (!seen.add(record.id)) continue;
        fresh++;
        if (_skipped.contains(record.id)) {
          stillPending++;
          continue;
        }
        switch (await _index(Asset.fromRecord(record))) {
          case _Outcome.indexed:
            indexed++;
          case _Outcome.skipped:
            _skipped.add(record.id);
            stillPending++;
          case _Outcome.waiting:
            waiting++;
            stillPending++;
        }
        onProgress?.call(progress());
      }

      if (result.items.length < pageSize) break;
      // A full page with nothing new means the list moved under us
      // (another device is indexing too); look further on.
      page = fresh == 0 ? page + 1 : stillPending ~/ pageSize + 1;
    }
    return progress();
  }

  Future<_Outcome> _index(Asset asset) async {
    final Uint8List? jpeg;
    try {
      jpeg = await source.jpegFor(asset);
    } on IndexSourceWaitingForWifi {
      return _Outcome.waiting;
    }
    if (jpeg == null) return _Outcome.skipped;

    final Float32List input;
    try {
      input = await _prepare(jpeg);
    } on Object {
      // Not a picture the phone can decode. However it fails, it is
      // this one file's problem, not a reason to stop.
      return _Outcome.skipped;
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
      return _Outcome.indexed;
    } on ClientException catch (e) {
      // Status 0 is no answer at all: stop rather than skip everything.
      if (e.statusCode == 0 || e.statusCode >= 500) rethrow;
      // Another device stored this photo's vector first: it is indexed.
      if (_isDuplicate(e)) return _Outcome.indexed;
      // Refused for this photo, most likely deleted a moment ago.
      return _Outcome.skipped;
    }
  }
}

enum _Outcome { indexed, skipped, waiting }

bool _isDuplicate(ClientException e) {
  final data = e.response['data'];
  if (data is! Map) return false;
  return data.values.any(
    (field) => field is Map && field['code'] == 'validation_not_unique',
  );
}
