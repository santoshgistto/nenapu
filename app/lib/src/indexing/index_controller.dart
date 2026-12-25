import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nenapu_ai/nenapu_ai.dart';

import 'image_model_source.dart';
import 'index_platform.dart' as platform;
import 'index_source.dart';
import 'indexer.dart';
import 'pending_photos.dart';
import 'scan_controller.dart';

export 'scan_controller.dart' show IndexPhase, IndexStatus;

/// Whether this device can index photos at all.
final indexSupportedProvider = Provider<bool>((ref) => platform.indexSupported);

final imageModelSourceProvider = Provider<ImageModelSource>(
  (ref) => platform.createImageModelSource(),
);

/// Turns a JPEG into the model's input. Decoding runs off the main
/// thread so scrolling stays smooth while photos are indexed.
final imagePrepareProvider =
    Provider<FutureOr<Float32List> Function(Uint8List jpeg)>(
      (ref) =>
          (jpeg) => compute(imageInput, jpeg),
    );

/// Whether the user has turned the search index on. Off until they do.
final indexEnabledProvider = AsyncNotifierProvider<ScanSwitch, bool>(
  _IndexEnabled.new,
);

class _IndexEnabled extends ScanSwitch {
  @override
  String get key => 'index.enabled';
}

final indexControllerProvider = NotifierProvider<IndexController, IndexStatus>(
  IndexController.new,
);

/// Gives every photo a vector, so that it can be found by describing it.
class IndexController extends ScanController<Embedder> {
  @override
  AsyncNotifierProvider<ScanSwitch, bool> get enabledProvider =>
      indexEnabledProvider;

  @override
  String get all => 'id != ""';

  @override
  String get done => 'index_state = "done"';

  @override
  Future<bool> downloaded() => ref.read(imageModelSourceProvider).downloaded();

  @override
  Future<Embedder> load(void Function(int received, int total) onProgress) =>
      ref.read(imageModelSourceProvider).load(onProgress: onProgress);

  @override
  Future<void> release(Embedder model) => model.close();

  @override
  PhotoScan scan(ScanSetup setup, Embedder model) => Indexer(
    client: setup.client,
    ownerId: setup.ownerId,
    givenUp: setup.givenUp,
    source: setup.source(DefaultIndexSource.indexEdge),
    embedder: model,
    prepare: ref.read(imagePrepareProvider),
  );
}
