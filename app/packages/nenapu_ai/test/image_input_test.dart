import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nenapu_ai/nenapu_ai.dart';

/// A picture split into four flat colours: red, green, blue, white.
Uint8List quadrants(int width, int height) {
  final picture = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final left = x < width / 2, top = y < height / 2;
      if (top && left) {
        picture.setPixelRgb(x, y, 255, 0, 0);
      } else if (top) {
        picture.setPixelRgb(x, y, 0, 255, 0);
      } else if (left) {
        picture.setPixelRgb(x, y, 0, 0, 255);
      } else {
        picture.setPixelRgb(x, y, 255, 255, 255);
      }
    }
  }
  return img.encodePng(picture);
}

/// The three channel values of the pixel at [x], [y].
List<double> pixel(Float32List input, int x, int y) => [
  for (var c = 0; c < 3; c++) input[c * 224 * 224 + y * 224 + x],
];

void main() {
  test('gives one value per channel per pixel of a 224 square', () {
    expect(imageInput(quadrants(224, 224)).length, 3 * 224 * 224);
  });

  test('lays the picture out channel by channel, scaled to -1..1', () {
    final input = imageInput(quadrants(224, 224));
    expect(pixel(input, 0, 0), [1.0, -1.0, -1.0]);
    expect(pixel(input, 223, 0), [-1.0, 1.0, -1.0]);
    expect(pixel(input, 0, 223), [-1.0, -1.0, 1.0]);
    expect(pixel(input, 223, 223), [1.0, 1.0, 1.0]);
  });

  test('squeezes any size and shape into the square', () {
    final input = imageInput(quadrants(640, 300));
    expect(input.length, 3 * 224 * 224);
    expect(pixel(input, 5, 5), [1.0, -1.0, -1.0]);
    expect(pixel(input, 218, 218), [1.0, 1.0, 1.0]);
  });

  test('reads JPEG as well as PNG', () {
    final picture = img.decodePng(quadrants(224, 224))!;
    final input = imageInput(img.encodeJpg(picture, quality: 95));
    expect(pixel(input, 20, 20)[0], closeTo(1.0, 0.1));
    expect(pixel(input, 20, 20)[1], closeTo(-1.0, 0.1));
  });

  test('rejects bytes that are not a picture', () {
    expect(
      () => imageInput(Uint8List.fromList([1, 2, 3])),
      throwsA(isA<NotAPicture>()),
    );
  });

  test('matches the reference preparation for a real picture', () {
    // The same file and the values Python's reference code produced
    // for it (scripts/ai/make_reference.py).
    final input = imageInput(
      File('test/fixtures/astronaut_224.png').readAsBytesSync(),
    );
    final first = pixel(input, 0, 0);
    expect(first[0], closeTo(0.113726, 1e-5));
    expect(first[1], closeTo(0.074510, 1e-5));
    expect(first[2], closeTo(0.145098, 1e-5));
    expect(pixel(input, 223, 223), [-1.0, -1.0, -1.0]);
  });

  group('cosine', () {
    test('is 1 for the same direction, whatever the length', () {
      expect(
        cosine(
          Float32List.fromList([1, 2, 3]),
          Float32List.fromList([2, 4, 6]),
        ),
        closeTo(1.0, 1e-6),
      );
    });

    test('is 0 for directions at right angles', () {
      expect(
        cosine(Float32List.fromList([1, 0]), Float32List.fromList([0, 5])),
        closeTo(0.0, 1e-6),
      );
    });

    test('rejects vectors of different lengths', () {
      expect(() => cosine(Float32List(2), Float32List(3)), throwsArgumentError);
    });
  });

  test('encodeVector matches the server encoding for a shared fixture', () {
    // The same vector and the encoding the Go server produced for it
    // (server/cmd-fixture, since removed).
    final fixtures = jsonDecode(
      File('test/fixtures/vector_fixtures.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final raw = Float32List.sublistView(
      base64Decode(fixtures['raw'] as String),
    );
    expect(encodeVector(raw), fixtures['normalized']);
    // Normalizing an already-normalized vector may move values by one
    // float32 rounding step, so compare direction, not exact bytes.
    final unit = Float32List.sublistView(
      base64Decode(fixtures['normalized'] as String),
    );
    final again = Float32List.sublistView(base64Decode(encodeVector(unit)));
    expect(cosine(again, unit), closeTo(1.0, 1e-6));
  });

  test('encodeVector produces 4096 characters', () {
    final vector = Float32List(768)..[0] = 1;
    expect(encodeVector(vector).length, 4096);
  });

  test('a vector of the wrong size or all zeros is rejected', () {
    expect(() => encodeVector(Float32List(10)), throwsArgumentError);
    expect(() => encodeVector(Float32List(768)), throwsArgumentError);
  });
}
