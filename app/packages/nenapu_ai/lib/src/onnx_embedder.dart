import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import 'embedder.dart';
import 'image_model.dart';
import 'sentencepiece.dart';
import 'vector_math.dart';

/// [Embedder] backed by the SigLIP 2 models running in ONNX Runtime.
///
/// Each side is optional, because each is a separate download: the
/// indexer loads only the image model, and search only the text model
/// with its tokenizer. Asking for a side that was not loaded throws.
class OnnxEmbedder implements Embedder {
  OnnxEmbedder({this._image, this._text, this._tokenizer});

  final SiglipImageModel? _image;
  final SiglipTextModel? _text;
  final SentencePieceBpe? _tokenizer;

  @override
  Future<Float32List> image(Float32List input) {
    final model = _image;
    if (model == null) {
      throw UnsupportedError('The image model has not been loaded.');
    }
    return model.embed(input);
  }

  @override
  Future<Float32List> text(String query) {
    final model = _text;
    if (model == null) {
      throw UnsupportedError('The text model has not been loaded.');
    }
    return model.embedIds(siglipInput(_tokenizerOrThrow(), query));
  }

  SentencePieceBpe _tokenizerOrThrow() {
    final tokenizer = _tokenizer;
    if (tokenizer == null) {
      throw UnsupportedError('The tokenizer has not been loaded.');
    }
    return tokenizer;
  }

  @override
  Future<void> close() async {
    await _image?.close();
    await _text?.close();
  }
}

/// The SigLIP 2 text model, loaded from an ONNX file on disk.
///
/// Tokenizing a query is added with the tokenizer (Task 7); until then
/// this class takes token ids that are already prepared.
class SiglipTextModel {
  SiglipTextModel._(this._session);

  final OrtSession _session;

  static Future<SiglipTextModel> load(String path, {int? threads}) async {
    final session = await OnnxRuntime().createSession(
      path,
      options: OrtSessionOptions(intraOpNumThreads: threads),
    );
    return SiglipTextModel._(session);
  }

  /// The vector for token ids prepared for the model: exactly 64 ids,
  /// ending with the end id and padded.
  Future<Float32List> embedIds(Int64List ids) async {
    if (ids.length != 64) {
      throw ArgumentError('Expected 64 token ids, got ${ids.length}');
    }
    final input = await OrtValue.fromList(ids, [1, 64]);
    try {
      final outputs = await _session.run({'input_ids': input});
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
      await input.dispose();
    }
  }

  Future<void> close() => _session.close();
}
