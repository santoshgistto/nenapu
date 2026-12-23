import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nenapu_media/nenapu_media.dart';

import 'pictures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a JPEG can be edited as it is', () async {
    expect(await photoForEditing(jpeg(40, 30)), jpeg(40, 30));
  });

  test('something that is not a picture cannot', () async {
    expect(
      await photoForEditing(Uint8List.fromList(List.filled(500, 7))),
      isNull,
    );
  });

  test('an animated picture cannot', () async {
    expect(await photoForEditing(gif(1)), isNotNull);
    expect(await photoForEditing(gif(2)), isNull);
  });

  test('a photo too large for the editor is made to fit', () async {
    Future<(int, int)> size(int width, int height) async {
      final out = img.decodeJpg((await photoForEditing(jpeg(width, height)))!)!;
      return (out.width, out.height);
    }

    expect(await size(1000, 9000), (910, 8192));
    expect(await size(9000, 1000), (8192, 910));
  });
}
