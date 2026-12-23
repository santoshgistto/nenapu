import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'vector_math.dart';

/// The number of values in a SigLIP 2 base vector.
const vectorLength = 768;

/// How a vector travels to the server: scaled to length 1, each value
/// as a little-endian float32, the whole thing base64-encoded. Every
/// client and the server use this one form.
String encodeVector(Float32List vector) {
  if (vector.length != vectorLength) {
    throw ArgumentError('Expected $vectorLength values, got ${vector.length}');
  }
  // Scale exactly as the Go server does (float32 scale, float32
  // multiply), so both sides store the same bytes.
  var sum = 0.0;
  for (final value in vector) {
    sum += value * value;
  }
  if (sum == 0) {
    throw ArgumentError('A vector of all zeros has no direction.');
  }
  final scale = Float32List(1)..[0] = 1 / math.sqrt(sum);
  final unit = Float32List(vectorLength);
  for (var i = 0; i < vectorLength; i++) {
    unit[i] = vector[i] * scale[0];
  }
  final bytes = ByteData(vectorLength * 4);
  for (var i = 0; i < vectorLength; i++) {
    bytes.setFloat32(i * 4, unit[i], Endian.little);
  }
  return base64Encode(bytes.buffer.asUint8List());
}
