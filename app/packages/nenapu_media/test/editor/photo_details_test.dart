import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nenapu_media/nenapu_media.dart';

import 'pictures.dart';

const _taken = 0x9003;
const _offset = 0x9011;

/// The instant the date and offset tags describe together.
DateTime _instant(img.ExifData exif) {
  final date = exif.exifIfd[_taken].toString();
  final offset = exif.exifIfd[_offset].toString();
  final iso = date.replaceFirst(':', '-').replaceFirst(':', '-');
  return DateTime.parse('${iso.replaceFirst(' ', 'T')}$offset').toUtc();
}

double _degrees(img.IfdValue value) =>
    value.toDouble() + value.toDouble(1) / 60 + value.toDouble(2) / 3600;

void main() {
  test('writes the date with its offset, and the place', () {
    final out = withPhotoDetails(
      jpeg(40, 30),
      takenAt: DateTime.utc(2024, 3, 3, 10),
      lat: 12.9716,
      lon: -77.5946,
    );
    final exif = img.decodeJpgExif(out)!;

    expect(_instant(exif), DateTime.utc(2024, 3, 3, 10));
    expect(exif.gpsIfd[1].toString(), 'N');
    expect(exif.gpsIfd[3].toString(), 'W');
    expect(_degrees(exif.gpsIfd[2]!), closeTo(12.9716, 0.0001));
    expect(_degrees(exif.gpsIfd[4]!), closeTo(77.5946, 0.0001));
    expect(img.decodeJpg(out)!.width, 40, reason: 'still a picture');
  });

  test('a place just under a whole degree stays valid', () {
    final out = withPhotoDetails(jpeg(40, 30), lat: -12.9999999, lon: 77);
    final gps = img.decodeJpgExif(out)!.gpsIfd;
    expect(gps[1].toString(), 'S');
    expect(_degrees(gps[2]!), closeTo(13, 0.0001));
    expect(gps[2]!.toDouble(1), lessThan(60));
    expect(gps[2]!.toDouble(2), lessThan(60));
  });

  test('leaves out what is not known', () {
    final exif = img.decodeJpgExif(withPhotoDetails(jpeg(40, 30)));
    expect(exif?.exifIfd[_taken], isNull);
    expect(exif?.gpsIfd[2], isNull, reason: '0, 0 means no place');
  });

  test('the same photo gives the same file every time', () {
    final photo = jpeg(40, 30);
    final taken = DateTime.utc(2024, 3, 3, 10);
    expect(
      withPhotoDetails(photo, takenAt: taken, lat: 1.5, lon: 2.5),
      withPhotoDetails(photo, takenAt: taken, lat: 1.5, lon: 2.5),
    );
  });
}
