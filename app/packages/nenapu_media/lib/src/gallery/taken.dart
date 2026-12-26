/// Where the date of a photo comes from, the surest first. The names are
/// also those the server stores.
enum TakenFrom {
  /// The camera wrote it into the file.
  camera,

  /// It is in the file's name.
  name,

  /// It is when the file was last changed.
  file,

  /// Nothing is known but when it reached the phone.
  added,
}

/// When something was taken, and where that comes from. The first of these
/// that is known counts: the [camera]'s date, one in the [name], when the
/// file was [modified] if that is over a day before it was [added] to the
/// phone, and when it was added.
({DateTime at, TakenFrom from}) takenOf({
  required DateTime? camera,
  required String name,
  required DateTime modified,
  required DateTime added,
  required DateTime now,
}) {
  if (camera != null) return (at: camera, from: TakenFrom.camera);
  if (dateInName(name, now: now) case final at?) {
    return (at: at, from: TakenFrom.name);
  }
  if (modified.year >= _earliest &&
      added.difference(modified) > const Duration(days: 1)) {
    return (at: modified, from: TakenFrom.file);
  }
  return (at: added, from: TakenFrom.added);
}

/// No phone wrote names or files before this year.
const _earliest = 1990;

/// Year, month and day, together or with something between them, and not
/// part of a longer number.
final _day = RegExp(
  r'(?<!\d)((?:19|20)\d\d)([-_.]?)(0[1-9]|1[0-2])\2(0[1-9]|[12]\d|3[01])(?!\d)',
);

/// The time that follows a day: 153000, 15-30-00, " at 3.30.00 PM". Pixel
/// phones add thousandths of a second.
final _time = RegExp(
  r'^(?:[-_ T.]|\s+at\s+)(\d{1,2})([-_.:]?)([0-5]\d)\2([0-5]\d)(?:\d{3})?'
  r'(?!\d)(?:\s*([AaPp])\.?[Mm])?',
);

/// The date a phone or an app put into a file's [name], such as
/// IMG-20220319-WA0001.jpg. Noon when it has only the day; null without
/// one that can be right.
DateTime? dateInName(String name, {required DateTime now}) {
  for (final day in _day.allMatches(name)) {
    final year = int.parse(day[1]!);
    final month = int.parse(day[3]!);
    final date = int.parse(day[4]!);
    var hour = 12, minute = 0, second = 0;
    final time = _time.firstMatch(name.substring(day.end));
    if (time != null) {
      final read = _hour(int.parse(time[1]!), time[5]);
      if (read != null) {
        hour = read;
        minute = int.parse(time[3]!);
        second = int.parse(time[4]!);
      }
    }
    // The Pixel's camera names its files by the time in Greenwich.
    final utc = time != null && name.startsWith('PXL_');
    final at = utc
        ? DateTime.utc(year, month, date, hour, minute, second)
        : DateTime(year, month, date, hour, minute, second);
    // 30 February would have become a day in March.
    if (at.month != month || at.day != date) continue;
    if (year < _earliest) continue;
    if (at.isAfter(now.add(const Duration(days: 1)))) continue;
    return at;
  }
  return null;
}

int? _hour(int hour, String? half) {
  if (half == null) return hour < 24 ? hour : null;
  if (hour < 1 || hour > 12) return null;
  return hour % 12 + (half.toLowerCase() == 'p' ? 12 : 0);
}
