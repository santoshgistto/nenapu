import 'package:flutter/foundation.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import 'face_geometry.dart';
import 'vector_math.dart';

/// The number of values in an SFace vector.
const faceVectorLength = 128;

/// A face in a photo: where it is, and what it looks like.
class FoundFace {
  const FoundFace({
    required this.box,
    required this.pixels,
    required this.score,
    required this.vector,
  });

  /// Its place in the upright photo.
  final Rect4 box;

  /// Its width in the copy of the photo that was read.
  final int pixels;

  /// How sure the model is that it is a face, 0 to 1.
  final double score;

  /// Faces of one person have vectors that point the same way. Length 1.
  final Float32List vector;
}

/// Where the time went while one photo was read.
class FaceTimes {
  /// Decoding the photo and making it ready for the models.
  Duration prepare = Duration.zero;

  /// Finding the faces.
  Duration find = Duration.zero;

  /// Cutting the faces out and reading them.
  Duration read = Duration.zero;
}

/// Finds the faces in a photo.
abstract class FaceReader {
  /// The faces in an encoded photo (JPEG, PNG, ...), clearest first;
  /// empty when there are none. Best given a copy with a long edge of
  /// [readEdge]. [times] is filled in when given.
  ///
  /// Throws [NotAPicture] when the bytes cannot be read.
  Future<List<FoundFace>> read(Uint8List encoded, {FaceTimes? times});

  /// Frees the models.
  Future<void> close();
}

/// [FaceReader] with YuNet, which finds faces, and SFace, which reads
/// them, running in ONNX Runtime.
class OnnxFaceReader implements FaceReader {
  OnnxFaceReader._(this._finder, this._reader);

  final OrtSession _finder;
  final OrtSession _reader;

  /// Loads the models from files on disk.
  static Future<OnnxFaceReader> load({
    required String finder,
    required String reader,
  }) async {
    final runtime = OnnxRuntime();
    final first = await runtime.createSession(finder);
    try {
      return OnnxFaceReader._(first, await runtime.createSession(reader));
    } on Object {
      await first.close();
      rethrow;
    }
  }

  @override
  Future<List<FoundFace>> read(Uint8List encoded, {FaceTimes? times}) async {
    final watch = Stopwatch()..start();
    // Decoding and cutting run off the main thread, so that scrolling
    // stays smooth.
    final photo = await compute(preparePhoto, encoded);
    times?.prepare = watch.elapsed;
    watch.reset();
    final outputs = await _run(_finder, 'input', photo.input, [
      1,
      3,
      photo.height,
      photo.width,
    ]);
    times?.find = watch.elapsed;
    watch.reset();
    final (spots, inputs) = await compute(_cut, (outputs, photo));
    final faces = [
      for (final (i, spot) in spots.indexed)
        FoundFace(
          box: spot.box,
          pixels: spot.pixels,
          score: spot.score,
          vector: normalized(
            (await _run(_reader, 'data', inputs[i], [
              1,
              3,
              faceSide,
              faceSide,
            ]))['fc1']!,
          ),
        ),
    ];
    times?.read = watch.elapsed;
    return faces;
  }

  @override
  Future<void> close() async {
    await _finder.close();
    await _reader.close();
  }
}

(List<FaceSpot>, List<Float32List>) _cut(
  (Map<String, Float32List>, PreparedPhoto) message,
) {
  final (outputs, photo) = message;
  final spots = decodeFaces(outputs, photo);
  return (spots, [for (final s in spots) cutFace(photo.photo, s.points)]);
}

Future<Map<String, Float32List>> _run(
  OrtSession session,
  String name,
  Float32List values,
  List<int> shape,
) async {
  final input = await OrtValue.fromList(values, shape);
  try {
    final outputs = await session.run({name: input});
    try {
      return {
        for (final MapEntry(:key, :value) in outputs.entries)
          key: Float32List.fromList([
            for (final v in await value.asFlattenedList())
              (v as num).toDouble(),
          ]),
      };
    } finally {
      for (final value in outputs.values) {
        await value.dispose();
      }
    }
  } finally {
    await input.dispose();
  }
}
