import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// A plain JPEG of the given size.
Uint8List jpeg(int width, int height) => img.encodeJpg(
  img.fill(
    img.Image(width: width, height: height),
    color: img.ColorRgb8(200, 90, 40),
  ),
);

/// A GIF with [frames] frames.
Uint8List gif(int frames) {
  final first = img.Image(width: 20, height: 20);
  for (var i = 1; i < frames; i++) {
    first.addFrame(
      img.fill(
        img.Image(width: 20, height: 20),
        color: img.ColorRgb8(i * 80, 0, 0),
      ),
    );
  }
  return img.encodeGif(first);
}
