import 'dart:typed_data';
import 'dart:ui' as ui;

import '../preview_size.dart';
import 'encode_jpeg.dart';

/// The longest side of a photo the editor is given, in pixels. Covers a
/// 50 megapixel camera.
const maxEditSide = 8192;

/// [encoded] ready for the editor, or null when it cannot be edited:
/// this device cannot read it, or it is animated and would lose its
/// movement.
///
/// The photo is returned as it is, unless a side is longer than
/// [maxEditSide]. Then it is made to fit, because the editor needs
/// several times the memory of the photo itself.
Future<Uint8List?> photoForEditing(Uint8List encoded) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(encoded);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final tooLarge =
        descriptor.width > maxEditSide || descriptor.height > maxEditSide;
    // When it fits, decoding is only a check, so a tiny copy will do.
    final (width, height) = previewSize(
      descriptor.width,
      descriptor.height,
      tooLarge ? maxEditSide : 16,
    );
    final codec = await descriptor.instantiateCodec(
      targetWidth: width,
      targetHeight: height,
    );
    try {
      if (codec.frameCount != 1) return null;
      final image = (await codec.getNextFrame()).image;
      try {
        return tooLarge ? await encodeJpeg(image, quality: 95) : encoded;
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
    }
  } on Object {
    return null;
  }
}
