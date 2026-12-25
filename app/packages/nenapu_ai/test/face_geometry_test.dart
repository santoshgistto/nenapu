import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:nenapu_ai/src/face_geometry.dart';

final _reference = jsonDecode(
  File('test/fixtures/face_reference.json').readAsStringSync(),
) as Map<String, dynamic>;

List<double> _doubles(dynamic list) => [
  for (final v in list as List) (v as num).toDouble(),
];

/// YuNet's outputs for a picture [width] by [height], zero except for
/// [cells]: stride to rows of index, cls, obj, 4 box and 10 point values.
Map<String, Float32List> _outputs(
  int width,
  int height,
  Map<int, List<List<double>>> cells,
) => {
  for (final stride in [8, 16, 32])
    for (final (kind, from, count) in [
      ('cls', 1, 1),
      ('obj', 2, 1),
      ('bbox', 3, 4),
      ('kps', 7, 10),
    ])
      '${kind}_$stride': () {
        final values = Float32List(
          (width ~/ stride) * (height ~/ stride) * count,
        );
        for (final cell in cells[stride] ?? const <List<double>>[]) {
          values.setAll(
            cell[0].toInt() * count,
            cell.sublist(from, from + count),
          );
        }
        return values;
      }(),
};

void main() {
  final photo = File('test/fixtures/astronaut.png').readAsBytesSync();
  final faces = _reference['faces'] as List;

  Map<String, Float32List> reference() => _outputs(512, 512, {
    for (final MapEntry(:key, :value)
        in (_reference['cells'] as Map<String, dynamic>).entries)
      int.parse(key): [for (final row in value as List) _doubles(row)],
  });

  test('prepares a picture for YuNet: blue first, 0 to 255, padded', () {
    final picture = img.Image(width: 100, height: 50);
    img.fill(picture, color: img.ColorRgb8(10, 20, 30));
    final prepared = preparePhoto(img.encodePng(picture));
    expect((prepared.width, prepared.height), (128, 64));
    expect(prepared.input.length, 3 * 128 * 64);
    const plane = 128 * 64;
    expect(
      [for (var c = 0; c < 3; c++) prepared.input[c * plane]],
      [30, 20, 10],
    );
    expect(prepared.input[100], 0, reason: 'padding on the right');
    expect(prepared.input[50 * 128], 0, reason: 'padding below');
  });

  test('keeps 1440 pixels to read faces from and looks for them in 960', () {
    final prepared = preparePhoto(
      img.encodeJpg(img.Image(width: 2000, height: 1000)),
    );
    expect((prepared.photo.width, prepared.photo.height), (1440, 720));
    expect((prepared.width, prepared.height), (960, 480));
  });

  test('finds the same face as OpenCV', () {
    final found = decodeFaces(reference(), preparePhoto(photo));
    expect(found, hasLength(faces.length));
    final expected = faces.single as Map<String, dynamic>;
    expect(found.single.score, closeTo(expected['score'] as double, 0.001));
    final box = found.single.box;
    final want = _doubles(expected['box']);
    for (final (got, wanted) in [
      (box.left, want[0]),
      (box.top, want[1]),
      (box.width, want[2]),
      (box.height, want[3]),
    ]) {
      expect(got * 512, closeTo(wanted, 0.5));
    }
    expect(found.single.pixels, want[2].round());
    final points = expected['points'] as List;
    for (var i = 0; i < 5; i++) {
      final [x, y] = _doubles(points[i]);
      expect(found.single.points[i].x, closeTo(x, 0.5));
      expect(found.single.points[i].y, closeTo(y, 0.5));
    }
  });

  test('straightens a face with the same matrix as the reference', () {
    final face = decodeFaces(reference(), preparePhoto(photo)).single;
    final got = straighten(face.points);
    final want = [
      for (final row in _reference['matrix'] as List) ..._doubles(row),
    ];
    expect(got[0], closeTo(want[0], 0.001));
    expect(got[1], closeTo(want[1], 0.001));
    expect(got[2], closeTo(want[2], 0.05));
    expect(got[3], closeTo(want[3], 0.001));
    expect(got[4], closeTo(want[4], 0.001));
    expect(got[5], closeTo(want[5], 0.05));
  });

  test('cuts the face out as OpenCV does', () {
    final prepared = preparePhoto(photo);
    final face = decodeFaces(reference(), prepared).single;
    final got = cutFace(prepared.photo, face.points);
    final want = img.decodePng(
      File('test/fixtures/astronaut_face.png').readAsBytesSync(),
    )!;
    var off = 0.0;
    for (final pixel in want) {
      final at = pixel.y * 112 + pixel.x;
      off += (got[at] - pixel.r).abs();
      off += (got[112 * 112 + at] - pixel.g).abs();
      off += (got[2 * 112 * 112 + at] - pixel.b).abs();
    }
    expect(off / got.length, lessThan(2));
  });

  /// One cell with a face [side] wide in the middle of it.
  List<double> cell(int index, int stride, double side, {double score = 1}) => [
    index.toDouble(),
    score,
    score,
    0.5,
    0.5,
    math.log(side / stride),
    math.log(side / stride),
    for (var i = 0; i < 10; i++) 0.5,
  ];

  PreparedPhoto blank(int width, int height) =>
      preparePhoto(img.encodePng(img.Image(width: width, height: height)));

  test('of overlapping finds, keeps the clearest', () {
    final found = decodeFaces(
      _outputs(320, 320, {
        8: [
          cell(400, 8, 60, score: 0.8),
          cell(401, 8, 60, score: 0.95),
          cell(410, 8, 60, score: 0.6),
        ],
      }),
      blank(320, 320),
    );
    expect(found.map((f) => f.score), [closeTo(0.95, 0.001)]);
  });

  test('leaves out faces under 18 pixels', () {
    final found = decodeFaces(
      _outputs(320, 320, {
        8: [cell(100, 8, 17), cell(410, 8, 19)],
      }),
      blank(320, 320),
    );
    expect(found.map((f) => f.pixels), [19]);
  });

  test('60 faces all come back, in their places', () {
    // 10 columns and 6 rows, 64 pixels apart, in a 640 by 384 picture.
    final cells = [
      for (var row = 0; row < 6; row++)
        for (var column = 0; column < 10; column++)
          cell((row * 8 + 4) * 80 + column * 8 + 4, 8, 40),
    ];
    final found = decodeFaces(_outputs(640, 384, {8: cells}), blank(640, 384));
    expect(found, hasLength(60));
    final places = {
      for (final f in found)
        (
          ((f.box.left + f.box.width / 2) * 640).round(),
          ((f.box.top + f.box.height / 2) * 384).round(),
        ),
    };
    expect(places, {
      for (var row = 0; row < 6; row++)
        for (var column = 0; column < 10; column++)
          (column * 64 + 36, row * 64 + 36),
    });
  });

  test('a face at the edge stays within the photo', () {
    final found = decodeFaces(
      _outputs(320, 320, {
        32: [cell(0, 32, 100), cell(99, 32, 100)],
      }),
      blank(320, 310),
    );
    expect(found, hasLength(2));
    for (final f in found) {
      expect(f.box.left, greaterThanOrEqualTo(0));
      expect(f.box.top, greaterThanOrEqualTo(0));
      expect(f.box.left + f.box.width, lessThanOrEqualTo(1));
      expect(f.box.top + f.box.height, lessThanOrEqualTo(1));
    }
  });

  test('a photo stored sideways is turned upright first', () {
    final sideways = img.copyRotate(
      img.decodePng(photo)!.convert(numChannels: 3),
      angle: -90,
    );
    sideways.exif.imageIfd.orientation = 6;
    final prepared = preparePhoto(img.encodeJpg(sideways, quality: 95));
    final upright = preparePhoto(photo);
    // The face's place holds the same colours as in the upright photo.
    var off = 0.0;
    for (var y = 100; y < 160; y++) {
      for (var x = 190; x < 260; x++) {
        final at = (y * 512 + x) * 3;
        off += (prepared.photo.rgb[at] - upright.photo.rgb[at]).abs();
      }
    }
    expect(off / (60 * 70), lessThan(6));
  });

  test('face pictures are small squares, also at the edge', () {
    final pictures = facePictures((
      photo,
      [
        (left: 0.35, top: 0.12, width: 0.18, height: 0.22),
        (left: 0.0, top: 0.9, width: 0.1, height: 0.1),
        (left: 0.0, top: 0.0, width: 1.0, height: 1.0),
      ],
    ));
    expect(pictures, hasLength(3));
    for (final picture in pictures) {
      final decoded = img.decodeJpg(picture)!;
      expect((decoded.width, decoded.height), (96, 96));
    }
    // The first one has the face: skin, not the dark background.
    final middle = img.decodeJpg(pictures.first)!.getPixel(48, 48);
    expect(middle.r, greaterThan(120));
    expect(facePictures((photo, const [])), isEmpty);
  });

  test('something that is not a picture says so', () {
    expect(
      () => preparePhoto(Uint8List.fromList([1, 2, 3])),
      throwsA(isA<NotAPicture>()),
    );
  });

  test('a face vector travels as 684 characters', () {
    final encoded = encodeVector(
      Float32List(128)..[3] = 2,
      length: faceVectorLength,
    );
    expect(encoded, hasLength(684));
    final bytes = base64Decode(encoded).buffer.asByteData();
    expect(bytes.getFloat32(12, Endian.little), 1);
    expect(() => encodeVector(Float32List(128)), throwsArgumentError);
  });
}
