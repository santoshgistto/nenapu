import 'package:nenapu_ai/nenapu_ai.dart';

/// Where the two face models come from on this device.
abstract class FaceModelSource {
  /// Whether both are already on the device.
  Future<bool> downloaded();

  /// Loads them, downloading them first if needed. [onProgress] reports
  /// the download of both together.
  Future<FaceReader> load({void Function(int received, int total)? onProgress});

  /// The size of the download.
  static final int bytes =
      ModelCatalog.faceFinder.bytes + ModelCatalog.faceReader.bytes;
}
