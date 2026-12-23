import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nenapu_media/nenapu_media.dart';

import 'pictures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fits the long edge and reports the full size', () async {
    final preview = await previewOfPhoto(jpeg(4000, 3000));
    expect((preview.width, preview.height), (4000, 3000));

    final small = img.decodeJpg(preview.jpeg)!;
    expect((small.width, small.height), (1440, 1080));
    final pixel = small.getPixel(700, 500);
    expect(pixel.r, closeTo(200, 6));
    expect(pixel.g, closeTo(90, 6));
    expect(pixel.b, closeTo(40, 6));
  });

  test('a small photo is not enlarged', () async {
    final preview = await previewOfPhoto(jpeg(800, 600));
    final small = img.decodeJpg(preview.jpeg)!;
    expect((small.width, small.height), (800, 600));
  });
}
