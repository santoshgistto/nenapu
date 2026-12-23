import 'package:nenapu_ai/nenapu_ai.dart';

/// Where the model that understands typed searches comes from on this
/// device. It is separate from the image model and larger, so it is
/// fetched only when somebody first searches.
abstract class SearchModelSource {
  /// The size of the download, in bytes.
  int get downloadBytes;

  /// Whether the files are already on the device.
  Future<bool> downloaded();

  /// Loads the model, downloading it first if needed. [onProgress]
  /// reports the download as bytes received and the total.
  Future<Embedder> load({void Function(int received, int total)? onProgress});
}
