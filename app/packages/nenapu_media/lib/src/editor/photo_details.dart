import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Exif tag numbers.
const _dateTaken = 0x9003;
const _dateTakenOffset = 0x9011;
const _latitudeRef = 1;
const _latitude = 2;
const _longitudeRef = 3;
const _longitude = 4;

/// Writes when and where a photo was taken into [jpeg], so other apps
/// see it too. Latitude and longitude 0, 0 mean the place is not known.
///
/// The date is written as this device's local time, with its offset.
Uint8List withPhotoDetails(
  Uint8List jpeg, {
  DateTime? takenAt,
  double lat = 0,
  double lon = 0,
}) {
  final hasPlace = lat != 0 || lon != 0;
  if (takenAt == null && !hasPlace) return jpeg;

  final exif = img.ExifData();
  if (takenAt != null) {
    final local = takenAt.toLocal();
    exif.exifIfd[_dateTaken] = img.IfdValueAscii(
      '${local.year.toString().padLeft(4, '0')}:${_two(local.month)}:'
      '${_two(local.day)} ${_two(local.hour)}:${_two(local.minute)}:'
      '${_two(local.second)}',
    );
    exif.exifIfd[_dateTakenOffset] = img.IfdValueAscii(
      _offsetText(local.timeZoneOffset),
    );
  }
  if (hasPlace) {
    exif.gpsIfd[_latitudeRef] = img.IfdValueAscii(lat < 0 ? 'S' : 'N');
    exif.gpsIfd[_latitude] = _degrees(lat);
    exif.gpsIfd[_longitudeRef] = img.IfdValueAscii(lon < 0 ? 'W' : 'E');
    exif.gpsIfd[_longitude] = _degrees(lon);
  }
  return img.injectJpgExif(jpeg, exif) ?? jpeg;
}

String _two(int value) => value.toString().padLeft(2, '0');

String _offsetText(Duration offset) {
  final minutes = offset.inMinutes.abs();
  final sign = offset.isNegative ? '-' : '+';
  return '$sign${_two(minutes ~/ 60)}:${_two(minutes % 60)}';
}

/// Degrees, minutes and seconds, the seconds in hundredths. Counted in
/// hundredths from the start, so rounding never gives 60 seconds.
img.IfdValueRational _degrees(double value) {
  final hundredths = (value.abs() * 360000).round();
  return img.IfdValueRational.list([
    img.Rational(hundredths ~/ 360000, 1),
    img.Rational(hundredths ~/ 6000 % 60, 1),
    img.Rational(hundredths % 6000, 100),
  ]);
}
