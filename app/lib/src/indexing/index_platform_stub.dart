import 'package:nenapu_ai/nenapu_ai.dart';

import '../people/face_model_source.dart';
import '../search/search_model_source.dart';
import 'image_model_source.dart';

/// Whether this device can index photos.
bool get indexSupported => false;

ImageModelSource createImageModelSource() => const _NoModel();

class _NoModel implements ImageModelSource {
  const _NoModel();

  @override
  Future<bool> downloaded() async => false;

  @override
  Future<Embedder> load({void Function(int received, int total)? onProgress}) =>
      throw UnsupportedError('Indexing is not available here.');
}

SearchModelSource createSearchModelSource() => const _NoSearchModel();

class _NoSearchModel implements SearchModelSource {
  const _NoSearchModel();

  @override
  int get downloadBytes => 0;

  @override
  Future<bool> downloaded() async => false;

  @override
  Future<Embedder> load({void Function(int received, int total)? onProgress}) =>
      throw UnsupportedError('Search is not available here.');
}

FaceModelSource createFaceModelSource() => const _NoFaceModels();

class _NoFaceModels implements FaceModelSource {
  const _NoFaceModels();

  @override
  Future<bool> downloaded() async => false;

  @override
  Future<FaceReader> load({
    void Function(int received, int total)? onProgress,
  }) => throw UnsupportedError('Grouping people is not available here.');
}
