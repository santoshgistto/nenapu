import 'dart:typed_data';
import 'dart:ui' as ui;

/// Whether the editor can open [encoded]: a still picture in a format
/// this device can read. An animated one would lose its movement.
Future<bool> canEditPhoto(Uint8List encoded) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(encoded);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    // A tiny target, so a large photo is not decoded at full size.
    final codec = await descriptor.instantiateCodec(targetWidth: 16);
    try {
      if (codec.frameCount != 1) return false;
      (await codec.getNextFrame()).image.dispose();
      return true;
    } finally {
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
    }
  } on Object {
    return false;
  }
}
