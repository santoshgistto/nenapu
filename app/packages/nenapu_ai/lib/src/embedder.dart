import 'dart:typed_data';

/// Turns pictures and text into vectors that can be compared with
/// each other: a picture and a description of it point the same way.
///
/// The indexer and the search screen depend on this interface, so
/// tests can stand in a fake and the model runtime stays in one place.
abstract class Embedder {
  /// The vector for one prepared picture (see imageInput), length 1.
  Future<Float32List> image(Float32List input);

  /// The vector for a typed search, length 1.
  Future<Float32List> text(String query);

  /// Frees the models. The embedder cannot be used afterwards.
  Future<void> close();
}
