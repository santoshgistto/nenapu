import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../people/face_model_source.dart';
import '../search/search_model_source.dart';
import 'image_model_source.dart';

/// Whether this device can index photos. Phones only, for now.
bool get indexSupported => Platform.isAndroid || Platform.isIOS;

ImageModelSource createImageModelSource() => _DeviceModel();

SearchModelSource createSearchModelSource() => _DeviceSearchModel();

FaceModelSource createFaceModelSource() => _DeviceFaceModels();

ModelStore? _sharedStore;

/// Models live in the app's private storage, where the phone does not
/// clear them to free space.
Future<ModelStore> _openStore() async {
  final existing = _sharedStore;
  if (existing != null) return existing;
  final support = await getApplicationSupportDirectory();
  final dir = Directory(p.join(support.path, 'models'));
  await dir.create(recursive: true);
  return _sharedStore = ModelStore(dir, http.Client());
}

class _DeviceModel implements ImageModelSource {
  @override
  Future<bool> downloaded() async =>
      (await _openStore()).has(ModelCatalog.image);

  @override
  Future<Embedder> load({
    void Function(int received, int total)? onProgress,
  }) async {
    final store = await _openStore();
    final file = await store.ensure(ModelCatalog.image, onProgress: onProgress);
    return OnnxEmbedder(image: await SiglipImageModel.load(file.path));
  }
}

class _DeviceSearchModel implements SearchModelSource {
  @override
  int get downloadBytes =>
      ModelCatalog.tokenizer.bytes + ModelCatalog.text.bytes;

  @override
  Future<bool> downloaded() async {
    final store = await _openStore();
    return await store.has(ModelCatalog.tokenizer) &&
        await store.has(ModelCatalog.text);
  }

  @override
  Future<Embedder> load({
    void Function(int received, int total)? onProgress,
  }) async {
    final store = await _openStore();
    // The small file first, so the count never runs backwards.
    final tokenizer = await store.ensure(
      ModelCatalog.tokenizer,
      onProgress: (received, _) => onProgress?.call(received, downloadBytes),
    );
    final text = await store.ensure(
      ModelCatalog.text,
      onProgress: (received, _) => onProgress?.call(
        ModelCatalog.tokenizer.bytes + received,
        downloadBytes,
      ),
    );
    return OnnxEmbedder(
      text: await SiglipTextModel.load(text.path),
      tokenizer: SentencePieceBpe.load(await tokenizer.readAsBytes()),
    );
  }
}

class _DeviceFaceModels implements FaceModelSource {
  @override
  Future<bool> downloaded() async {
    final store = await _openStore();
    return await store.has(ModelCatalog.faceFinder) &&
        await store.has(ModelCatalog.faceReader);
  }

  @override
  Future<FaceReader> load({
    void Function(int received, int total)? onProgress,
  }) async {
    final store = await _openStore();
    final finder = await store.ensure(
      ModelCatalog.faceFinder,
      onProgress: (received, _) =>
          onProgress?.call(received, FaceModelSource.bytes),
    );
    final reader = await store.ensure(
      ModelCatalog.faceReader,
      onProgress: (received, _) => onProgress?.call(
        ModelCatalog.faceFinder.bytes + received,
        FaceModelSource.bytes,
      ),
    );
    return OnnxFaceReader.load(finder: finder.path, reader: reader.path);
  }
}
