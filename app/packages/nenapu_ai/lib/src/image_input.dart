import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// The side of the square the SigLIP 2 image model looks at.
const _side = 224;

/// How many numbers [imageInput] returns: three channels of a 224 square.
const imageInputLength = 3 * _side * _side;

/// The bytes could not be read as a picture.
class NotAPicture implements Exception {
  const NotAPicture();

  @override
  String toString() => 'The file could not be read as a picture.';
}

/// Prepares an encoded picture (JPEG, PNG, ...) for the SigLIP 2 image
/// model.
///
/// The whole picture is squeezed into a 224 square, ignoring its
/// shape, as the model was trained. The result is laid out channel by
/// channel (all red, then all green, then all blue), each value scaled
/// from 0..255 to -1..1.
Float32List imageInput(Uint8List encoded) {
  img.Image? picture;
  try {
    picture = img.decodeImage(encoded);
  } on Object {
    picture = null;
  }
  if (picture == null) throw const NotAPicture();

  if (picture.width != _side || picture.height != _side) {
    picture = img.copyResize(
      picture,
      width: _side,
      height: _side,
      interpolation: img.Interpolation.linear,
    );
  }
  if (picture.format != img.Format.uint8 || picture.numChannels < 3) {
    picture = picture.convert(format: img.Format.uint8, numChannels: 3);
  }

  const plane = _side * _side;
  final input = Float32List(imageInputLength);
  for (final pixel in picture) {
    final at = pixel.y * _side + pixel.x;
    input[at] = pixel.r / 127.5 - 1;
    input[plane + at] = pixel.g / 127.5 - 1;
    input[2 * plane + at] = pixel.b / 127.5 - 1;
  }
  return input;
}
