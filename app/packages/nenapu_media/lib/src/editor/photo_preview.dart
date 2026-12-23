import 'dart:typed_data';
import 'dart:ui' as ui;

import '../preview_size.dart';
import 'encode_jpeg.dart';

/// A small copy of a photo, with the size of the photo itself.
class PhotoPreview {
  const PhotoPreview({
    required this.jpeg,
    required this.width,
    required this.height,
  });

  final Uint8List jpeg;

  /// The full photo's size in pixels, not the preview's.
  final int width;
  final int height;
}

/// Makes the preview of a photo that is not in the phone's gallery.
Future<PhotoPreview> previewOfPhoto(
  Uint8List encoded, {
  int longEdge = 1440,
  int quality = 80,
}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(encoded);
  final descriptor = await ui.ImageDescriptor.encoded(buffer);
  final (fullWidth, fullHeight) = (descriptor.width, descriptor.height);
  final (width, height) = previewSize(fullWidth, fullHeight, longEdge);
  final codec = await descriptor.instantiateCodec(
    targetWidth: width,
    targetHeight: height,
  );
  final image = (await codec.getNextFrame()).image;
  try {
    return PhotoPreview(
      jpeg: await encodeJpeg(image, quality: quality),
      width: fullWidth,
      height: fullHeight,
    );
  } finally {
    image.dispose();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
  }
}
