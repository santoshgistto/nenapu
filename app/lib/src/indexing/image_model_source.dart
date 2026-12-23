import 'package:nenapu_ai/nenapu_ai.dart';

/// Where the image model comes from on this device.
abstract class ImageModelSource {
  /// Whether the model file is already on the device.
  Future<bool> downloaded();

  /// Loads the model, downloading it first if needed. [onProgress]
  /// reports the download as bytes received and the total.
  Future<Embedder> load({void Function(int received, int total)? onProgress});
}
