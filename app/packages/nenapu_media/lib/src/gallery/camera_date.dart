import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

const _taken = 0x9003;
const _takenOffset = 0x9011;

/// The date a camera wrote into the photo [file], or null.
///
/// Android's index has none for photos of cameras that do not say their
/// time zone, unless it can guess it, so its silence does not settle it.
Future<DateTime?> cameraDate(File file, {required DateTime now}) async {
  try {
    final open = await file.open();
    final Uint8List start;
    try {
      start = await open.read(_searched);
    } finally {
      await open.close();
    }
    return cameraDateIn(start, now: now);
  } on FileSystemException {
    return null;
  }
}

/// JPEG and HEIC keep it near the start.
const _searched = 256 << 10;

final _date = RegExp(r'^(\d{4}):(\d\d):(\d\d) (\d\d):(\d\d):(\d\d)');
final _offset = RegExp(r'^([+-])(\d\d):(\d\d)');

DateTime? cameraDateIn(Uint8List start, {required DateTime now}) {
  const mark = [0x45, 0x78, 0x69, 0x66, 0, 0]; // Exif
  for (var at = 0; at + mark.length < start.length; at++) {
    var same = 0;
    while (same < mark.length && start[at + same] == mark[same]) {
      same++;
    }
    if (same < mark.length) continue;
    try {
      final details = img.ExifData.fromInputBuffer(
        img.InputBuffer(Uint8List.sublistView(start, at + mark.length)),
      ).exifIfd;
      final date = _read(
        details[_taken]?.toString() ?? '',
        details[_takenOffset]?.toString() ?? '',
      );
      if (date != null &&
          date.year >= 1990 &&
          !date.isAfter(now.add(const Duration(days: 1)))) {
        return date;
      }
    } on Object {
      // Not what it looked like, or cut off.
    }
  }
  return null;
}

DateTime? _read(String text, String offset) {
  final match = _date.firstMatch(text);
  if (match == null) return null;
  final [year, month, day, hour, minute, second] = [
    for (var i = 1; i <= 6; i++) int.parse(match[i]!),
  ];
  final utc = DateTime.utc(year, month, day, hour, minute, second);
  // Cameras whose clock was never set write zeros.
  if (utc.month != month || utc.day != day) return null;
  final zone = _offset.firstMatch(offset);
  if (zone == null) {
    return DateTime(year, month, day, hour, minute, second);
  }
  final ahead = Duration(
    hours: int.parse(zone[2]!),
    minutes: int.parse(zone[3]!),
  );
  return zone[1] == '+' ? utc.subtract(ahead) : utc.add(ahead);
}
