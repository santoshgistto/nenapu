import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import 'image_input.dart';
import 'vector_math.dart';

/// The SigLIP 2 image model, loaded from an ONNX file on disk.
class SiglipImageModel {
  SiglipImageModel._(this._session);

  final OrtSession _session;

  /// Loads the model at [path]. [threads] limits how many CPU threads
  /// one picture may use; leave it out for the runtime's own choice.
  static Future<SiglipImageModel> load(String path, {int? threads}) async {
    final session = await OnnxRuntime().createSession(
      path,
      options: OrtSessionOptions(intraOpNumThreads: threads),
    );
    return SiglipImageModel._(session);
  }

  /// The vector for one prepared picture (see [imageInput]), scaled to
  /// length 1.
  Future<Float32List> embed(Float32List input) async {
    if (input.length != imageInputLength) {
      throw ArgumentError(
        'Expected $imageInputLength values, got ${input.length}',
      );
    }
    final pixels = await OrtValue.fromList(input, [1, 3, 224, 224]);
    try {
      final outputs = await _session.run({'pixel_values': pixels});
      try {
        final pooled = outputs['pooler_output'];
        if (pooled == null) {
          throw StateError('The model returned no pooler_output.');
        }
        final values = await pooled.asFlattenedList();
        return normalized(
          Float32List.fromList([for (final v in values) (v as num).toDouble()]),
        );
      } finally {
        for (final value in outputs.values) {
          await value.dispose();
        }
      }
    } finally {
      await pixels.dispose();
    }
  }

  Future<void> close() => _session.close();
}
