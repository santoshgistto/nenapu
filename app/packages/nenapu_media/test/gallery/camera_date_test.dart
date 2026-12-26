import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nenapu_media/src/gallery/camera_date.dart';

final _now = DateTime(2026, 12, 26);

Uint8List _jpeg(String? date, {String? offset}) {
  final exif = img.ExifData();
  exif.imageIfd['Model'] = 'Old camera';
  if (date != null) exif.exifIfd[0x9003] = img.IfdValueAscii(date);
  if (offset != null) exif.exifIfd[0x9011] = img.IfdValueAscii(offset);
  final plain = img.encodeJpg(img.Image(width: 600, height: 400));
  return img.injectJpgExif(plain, exif)!;
}

void main() {
  test('reads it, by the clock of the camera', () {
    expect(
      cameraDateIn(_jpeg('2015:07:08 09:10:11'), now: _now),
      DateTime(2015, 7, 8, 9, 10, 11),
    );
    expect(
      cameraDateIn(_jpeg('2015:07:08 09:10:11', offset: '+05:30'), now: _now),
      DateTime.utc(2015, 7, 8, 3, 40, 11),
    );
  });

  test('from the start of a file, wherever it is', () {
    // HEIC keeps it in a box of its own.
    final file = Uint8List.fromList([
      ...List.filled(500, 7),
      ...'Exif'.codeUnits,
      ..._jpeg('2015:07:08 09:10:11'),
    ]);
    final start = Uint8List.sublistView(file, 0, file.length - 200);
    expect(cameraDateIn(start, now: _now), DateTime(2015, 7, 8, 9, 10, 11));
  });

  test('none without one that can be right', () {
    for (final date in [
      null,
      '0000:00:00 00:00:00',
      '1970:01:01 00:00:00',
      '2015:02:30 10:00:00',
      '2031:01:01 10:00:00',
      'yesterday',
    ]) {
      expect(cameraDateIn(_jpeg(date), now: _now), isNull, reason: date);
    }
    for (final junk in ['', 'Exif', 'Exif\u0000\u0000II*']) {
      expect(
        cameraDateIn(Uint8List.fromList(junk.codeUnits), now: _now),
        isNull,
      );
    }
  });
}
