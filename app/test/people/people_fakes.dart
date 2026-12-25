import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:nenapu/src/people/face_model_source.dart';
import 'package:nenapu_ai/nenapu_ai.dart';

/// Stands in for the models. Finds one face in every picture, none in one
/// that spells "empty"; "broken" is not a picture.
class FakeFaceReader implements FaceReader {
  int reads = 0;
  bool closed = false;

  /// How many of the next photos make the model fail.
  int failures = 0;

  /// When set, every photo waits here while it is being read.
  Completer<void>? hold;

  @override
  Future<List<FoundFace>> read(Uint8List encoded, {FaceTimes? times}) async {
    reads++;
    await hold?.future;
    if (failures > 0) {
      failures--;
      throw RangeError('not in range');
    }
    final text = utf8.decode(encoded, allowMalformed: true);
    if (text == 'broken') throw const NotAPicture();
    if (text == 'empty') return const [];
    return [
      FoundFace(
        box: (left: 0.1, top: 0.2, width: 0.3, height: 0.4),
        pixels: 120,
        score: 0.9,
        vector: Float32List(faceVectorLength)..[0] = 1,
      ),
    ];
  }

  @override
  Future<void> close() async => closed = true;
}

class FakeFaceModels implements FaceModelSource {
  bool onDevice = false;
  int loads = 0;

  /// When set, the download waits here.
  Completer<void>? hold;
  final reader = FakeFaceReader();

  @override
  Future<bool> downloaded() async => onDevice;

  @override
  Future<FaceReader> load({
    void Function(int received, int total)? onProgress,
  }) async {
    loads++;
    await hold?.future;
    onDevice = true;
    return reader;
  }
}
