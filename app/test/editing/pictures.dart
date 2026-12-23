import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// A plain JPEG. Another [shade] gives another file.
Uint8List jpeg(int width, int height, {int shade = 90}) => img.encodeJpg(
  img.fill(
    img.Image(width: width, height: height),
    color: img.ColorRgb8(200, shade, 40),
  ),
);
