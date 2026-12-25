import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'image_input.dart' show NotAPicture;

/// A rectangle as fractions of a picture's width and height.
typedef Rect4 = ({double left, double top, double width, double height});

typedef Point = ({double x, double y});

/// The long edge of the copy that faces are read from, and of the smaller
/// one they are looked for in.
const readEdge = 1440;
const _findEdge = 960;

/// SFace looks at a square of this side.
const faceSide = 112;

/// YuNet wants sides that are a multiple of its coarsest step.
const _strides = [8, 16, 32];

const _minScore = 0.7;
const _maxOverlap = 0.3;
const _minPixels = 18;
const _maxFaces = 100;

/// Where SFace expects the eyes, the tip of the nose and the corners of
/// the mouth, in the order YuNet gives them.
const List<Point> _places = [
  (x: 38.2946, y: 51.6963),
  (x: 73.5318, y: 51.5014),
  (x: 56.0252, y: 71.7366),
  (x: 41.5493, y: 92.3655),
  (x: 70.7299, y: 92.2041),
];

/// An upright picture as plain red, green and blue bytes.
class Pixels {
  const Pixels(this.width, this.height, this.rgb);

  final int width;
  final int height;
  final Uint8List rgb;
}

/// A photo ready to be looked at.
class PreparedPhoto {
  const PreparedPhoto({
    required this.photo,
    required this.input,
    required this.width,
    required this.height,
    required this.scale,
  });

  /// The copy that faces are cut out of.
  final Pixels photo;

  /// YuNet's input, [width] by [height] with the padding.
  final Float32List input;
  final int width;
  final int height;

  /// How many pixels of [photo] one pixel of [input] covers.
  final double scale;
}

/// A face that was found and not yet read. [points] are in pixels of the
/// photo.
class FaceSpot {
  const FaceSpot({
    required this.box,
    required this.pixels,
    required this.score,
    required this.points,
  });

  final Rect4 box;
  final int pixels;
  final double score;
  final List<Point> points;
}

/// Decodes a photo, turns it upright and prepares it for YuNet.
PreparedPhoto preparePhoto(Uint8List encoded) {
  final photo = _fitted(_upright(encoded), readEdge);
  final small = _fitted(photo, _findEdge);
  int padded(int side) => (side + _strides.last - 1) & -_strides.last;
  final width = padded(small.width), height = padded(small.height);
  final plane = width * height;
  final input = Float32List(3 * plane);
  final from = _rgb(small);
  for (var y = 0; y < small.height; y++) {
    var at = y * small.width * 3;
    for (var to = y * width; to < y * width + small.width; to++, at += 3) {
      input[to] = from[at + 2].toDouble();
      input[plane + to] = from[at + 1].toDouble();
      input[2 * plane + to] = from[at].toDouble();
    }
  }
  return PreparedPhoto(
    photo: Pixels(photo.width, photo.height, _rgb(photo)),
    input: input,
    width: width,
    height: height,
    scale: photo.width / small.width,
  );
}

/// The photo in 8-bit RGB, turned upright.
img.Image _upright(Uint8List encoded) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(encoded);
    if (decoded != null) decoded = img.bakeOrientation(decoded);
    if (decoded != null &&
        (decoded.format != img.Format.uint8 || decoded.numChannels != 3)) {
      decoded = decoded.convert(format: img.Format.uint8, numChannels: 3);
    }
  } on Object {
    decoded = null;
  }
  return decoded ?? (throw const NotAPicture());
}

/// Small square JPEGs of the places in [boxes], with some room around
/// each. For looking at, not for reading.
List<Uint8List> facePictures((Uint8List encoded, List<Rect4> boxes) from) {
  final (encoded, boxes) = from;
  if (boxes.isEmpty) return const [];
  final photo = _upright(encoded);
  return [
    for (final box in boxes)
      () {
        final width = box.width * photo.width;
        final height = box.height * photo.height;
        final side = math
            .max(
              1,
              math.min(
                1.4 * math.max(width, height),
                math.min(photo.width, photo.height),
              ),
            )
            .round();
        int start(double middle, int of) =>
            (middle - side / 2).round().clamp(0, of - side);
        return img.encodeJpg(
          img.copyResize(
            img.copyCrop(
              photo,
              x: start(box.left * photo.width + width / 2, photo.width),
              y: start(box.top * photo.height + height / 2, photo.height),
              width: side,
              height: side,
            ),
            width: _pictureSide,
            height: _pictureSide,
            interpolation: img.Interpolation.average,
          ),
          quality: 80,
        );
      }(),
  ];
}

const _pictureSide = 96;

img.Image _fitted(img.Image picture, int edge) {
  final long = math.max(picture.width, picture.height);
  if (long <= edge) return picture;
  int scaled(int side) => math.max(1, (side * edge / long).round());
  return img.copyResize(
    picture,
    width: scaled(picture.width),
    height: scaled(picture.height),
    interpolation: img.Interpolation.average,
  );
}

Uint8List _rgb(img.Image picture) =>
    picture.getBytes(order: img.ChannelOrder.rgb);

/// Reads the faces out of YuNet's outputs, by name, for [photo]. The
/// clearest come first.
List<FaceSpot> decodeFaces(
  Map<String, Float32List> outputs,
  PreparedPhoto photo,
) {
  final found = <_Candidate>[];
  for (final stride in _strides) {
    final cls = outputs['cls_$stride']!, obj = outputs['obj_$stride']!;
    final box = outputs['bbox_$stride']!, points = outputs['kps_$stride']!;
    final columns = photo.width ~/ stride;
    for (var i = 0; i < cls.length; i++) {
      final score = math.sqrt(cls[i].clamp(0, 1) * obj[i].clamp(0, 1));
      if (score < _minScore) continue;
      final column = i % columns, row = i ~/ columns;
      final x = (column + box[4 * i]) * stride;
      final y = (row + box[4 * i + 1]) * stride;
      final w = math.exp(box[4 * i + 2]) * stride;
      final h = math.exp(box[4 * i + 3]) * stride;
      found.add(
        _Candidate(score, x - w / 2, y - h / 2, w, h, [
          for (var p = 0; p < 5; p++)
            (
              x: (points[10 * i + 2 * p] + column) * stride * photo.scale,
              y: (points[10 * i + 2 * p + 1] + row) * stride * photo.scale,
            ),
        ]),
      );
    }
  }
  found.sort((a, b) => b.score.compareTo(a.score));

  final kept = <_Candidate>[];
  for (final face in found) {
    if (kept.every((other) => face.overlap(other) <= _maxOverlap)) {
      kept.add(face);
    }
  }

  final width = photo.photo.width, height = photo.photo.height;
  final faces = <FaceSpot>[];
  for (final face in kept) {
    final pixels = (face.width * photo.scale).round();
    if (pixels < _minPixels) continue;
    double part(double value, int side) =>
        (value * photo.scale / side).clamp(0.0, 1.0);
    final left = part(face.left, width), top = part(face.top, height);
    final right = part(face.left + face.width, width);
    final bottom = part(face.top + face.height, height);
    if (right <= left || bottom <= top) continue;
    faces.add(
      FaceSpot(
        box: (left: left, top: top, width: right - left, height: bottom - top),
        pixels: pixels,
        score: face.score,
        points: face.points,
      ),
    );
    if (faces.length == _maxFaces) break;
  }
  return faces;
}

class _Candidate {
  const _Candidate(
    this.score,
    this.left,
    this.top,
    this.width,
    this.height,
    this.points,
  );

  final double score, left, top, width, height;
  final List<Point> points;

  /// The part of both together that they share.
  double overlap(_Candidate other) {
    final w =
        math.min(left + width, other.left + other.width) -
        math.max(left, other.left);
    final h =
        math.min(top + height, other.top + other.height) -
        math.max(top, other.top);
    if (w <= 0 || h <= 0) return 0;
    final shared = w * h;
    return shared / (width * height + other.width * other.height - shared);
  }
}

/// The turn, scale and shift that best bring five points to where SFace
/// expects them (least squares), as the rows a b c, d e f of
/// x' = ax + by + c, y' = dx + ey + f.
List<double> straighten(List<Point> points) {
  Point middle(List<Point> of) => (
    x: of.fold(0.0, (sum, p) => sum + p.x) / of.length,
    y: of.fold(0.0, (sum, p) => sum + p.y) / of.length,
  );
  final from = middle(points), to = middle(_places);
  var size = 0.0, along = 0.0, across = 0.0;
  for (var i = 0; i < points.length; i++) {
    final x = points[i].x - from.x, y = points[i].y - from.y;
    final u = _places[i].x - to.x, v = _places[i].y - to.y;
    size += x * x + y * y;
    along += x * u + y * v;
    across += x * v - y * u;
  }
  // All five points in one place say nothing; keep the face as it is.
  final a = size == 0 ? 1.0 : along / size;
  final b = size == 0 ? 0.0 : across / size;
  return [
    a, -b, to.x - a * from.x + b * from.y, //
    b, a, to.y - b * from.x - a * from.y,
  ];
}

/// The face with these [points] as SFace's input: upright, 112 by 112,
/// all red, then all green, then all blue, 0 to 255.
Float32List cutFace(Pixels photo, List<Point> points) {
  final [a, _, c, b, _, f] = straighten(points);
  // The way back: from a pixel of the square to a place in the photo.
  final size = a * a + b * b;
  const plane = faceSide * faceSide;
  final input = Float32List(3 * plane);
  if (size == 0) return input;

  int at(int x, int y, int channel) =>
      x < 0 || y < 0 || x >= photo.width || y >= photo.height
      ? 0
      : photo.rgb[(y * photo.width + x) * 3 + channel];

  for (var v = 0; v < faceSide; v++) {
    for (var u = 0; u < faceSide; u++) {
      final x = (a * (u - c) + b * (v - f)) / size;
      final y = (a * (v - f) - b * (u - c)) / size;
      final left = x.floor(), top = y.floor();
      final dx = x - left, dy = y - top;
      for (var channel = 0; channel < 3; channel++) {
        final value =
            (at(left, top, channel) * (1 - dx) +
                    at(left + 1, top, channel) * dx) *
                (1 - dy) +
            (at(left, top + 1, channel) * (1 - dx) +
                    at(left + 1, top + 1, channel) * dx) *
                dy;
        input[channel * plane + v * faceSide + u] = value.roundToDouble();
      }
    }
  }
  return input;
}
