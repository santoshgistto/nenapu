/// The pixel size of a preview: the same shape as the original, with
/// its long edge at most [longEdge], and never enlarged.
(int, int) previewSize(int width, int height, int longEdge) {
  if (width <= 0 || height <= 0) return (longEdge, longEdge);
  final long = width > height ? width : height;
  if (long <= longEdge) return (width, height);
  final scale = longEdge / long;
  int scaled(int side) => (side * scale).round().clamp(1, longEdge);
  return (scaled(width), scaled(height));
}
