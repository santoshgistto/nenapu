import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// [image] as a JPEG, encoded away from the UI thread.
Future<Uint8List> encodeJpeg(ui.Image image, {required int quality}) async {
  final pixels = await image.toByteData();
  return compute(_encode, (
    pixels!.buffer.asUint8List(),
    image.width,
    image.height,
    quality,
  ));
}

Uint8List _encode((Uint8List, int, int, int) job) {
  final (pixels, width, height, quality) = job;
  return img.encodeJpg(
    img.Image.fromBytes(
      width: width,
      height: height,
      bytes: pixels.buffer,
      numChannels: 4,
    ),
    quality: quality,
  );
}
