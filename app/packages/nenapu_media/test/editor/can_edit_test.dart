import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu_media/nenapu_media.dart';

import 'pictures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a JPEG can be edited', () async {
    expect(await canEditPhoto(jpeg(40, 30)), isTrue);
  });

  test('something that is not a picture cannot', () async {
    expect(
      await canEditPhoto(Uint8List.fromList(List.filled(500, 7))),
      isFalse,
    );
  });

  test('an animated picture cannot', () async {
    expect(await canEditPhoto(gif(1)), isTrue);
    expect(await canEditPhoto(gif(2)), isFalse);
  });
}
