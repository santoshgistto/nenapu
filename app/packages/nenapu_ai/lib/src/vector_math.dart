import 'dart:math' as math;
import 'dart:typed_data';

/// How alike two vectors are in direction: 1 the same, 0 unrelated.
double cosine(Float32List a, Float32List b) {
  if (a.length != b.length) {
    throw ArgumentError('Vectors differ in length: ${a.length}, ${b.length}');
  }
  var dot = 0.0, lengthA = 0.0, lengthB = 0.0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    lengthA += a[i] * a[i];
    lengthB += b[i] * b[i];
  }
  if (lengthA == 0 || lengthB == 0) return 0;
  return dot / math.sqrt(lengthA * lengthB);
}

/// [vector] scaled to length 1. A zero vector is returned unchanged.
Float32List normalized(Float32List vector) {
  var sum = 0.0;
  for (final value in vector) {
    sum += value * value;
  }
  if (sum == 0) return Float32List.fromList(vector);
  final length = math.sqrt(sum);
  return Float32List.fromList([for (final value in vector) value / length]);
}
