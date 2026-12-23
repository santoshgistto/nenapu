import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'image_model_source.dart';

/// Whether this device can index photos. Phones only, for now.
bool get indexSupported => Platform.isAndroid || Platform.isIOS;

ImageModelSource createImageModelSource() => _DeviceModel();

/// Keeps the model in the app's private storage, where the phone does
/// not clear it to free space.
class _DeviceModel implements ImageModelSource {
  ModelStore? _store;

  Future<ModelStore> _open() async {
    final existing = _store;
    if (existing != null) return existing;
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'models'));
    await dir.create(recursive: true);
    return _store = ModelStore(dir, http.Client());
  }

  @override
  Future<bool> downloaded() async => (await _open()).has(ModelCatalog.image);

  @override
  Future<Embedder> load({
    void Function(int received, int total)? onProgress,
  }) async {
    final store = await _open();
    final file = await store.ensure(ModelCatalog.image, onProgress: onProgress);
    return OnnxEmbedder(image: await SiglipImageModel.load(file.path));
  }
}
