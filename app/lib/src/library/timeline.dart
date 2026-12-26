import 'asset.dart';

/// The assets of one calendar day, or of one month.
class TimelineSection {
  const TimelineSection({required this.day, required this.assets});

  /// Midnight at the start of the day or month, in the viewer's time zone.
  final DateTime day;

  /// Newest first.
  final List<Asset> assets;
}

/// The timeline's order: newest first, and for photos of the same
/// moment (an edit and its original) the latest upload first.
int newestFirst(Asset a, Asset b) {
  final byDate = b.sortDate.compareTo(a.sortDate);
  return byDate != 0 ? byDate : b.created.compareTo(a.created);
}

/// Groups [assets] into calendar days, or into months, newest first and
/// newest asset first within each.
///
/// A photo belongs to the day it was on where the viewer is, so times
/// are converted with [toLocal] before the day is read off.
List<TimelineSection> groupByDay(
  List<Asset> assets, {
  DateTime Function(DateTime)? toLocal,
  bool months = false,
}) {
  final convert = toLocal ?? (DateTime d) => d.toLocal();
  final sorted = [...assets]..sort(newestFirst);

  final sections = <TimelineSection>[];
  for (final asset in sorted) {
    final local = convert(asset.sortDate);
    final date = months ? 1 : local.day;
    final day = local.isUtc
        ? DateTime.utc(local.year, local.month, date)
        : DateTime(local.year, local.month, date);
    if (sections.isEmpty || sections.last.day != day) {
      sections.add(TimelineSection(day: day, assets: [asset]));
    } else {
      sections.last.assets.add(asset);
    }
  }
  return sections;
}

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Such as "December" for 12.
String monthName(int month) => _months[month - 1];

/// "Today", "Yesterday", or a date such as "22 December 2026".
String dayLabel(DateTime day, {DateTime? today}) {
  final now = today ?? DateTime.now();
  bool sameDay(DateTime other) =>
      day.year == other.year &&
      day.month == other.month &&
      day.day == other.day;

  if (sameDay(now)) return 'Today';
  if (sameDay(DateTime(now.year, now.month, now.day - 1))) return 'Yesterday';
  return '${day.day} ${_months[day.month - 1]} ${day.year}';
}

/// Such as "22 Dec 2026", where there is little room.
String shortDayLabel(DateTime day, {DateTime? today}) {
  if (dayDetail(day, today: today) != null) return dayLabel(day, today: today);
  return '${day.day} ${_months[day.month - 1].substring(0, 3)} ${day.year}';
}

/// Such as "December 2026".
String monthLabel(DateTime day) => '${_months[day.month - 1]} ${day.year}';

/// The date to show beside "Today" and "Yesterday"; null for other days,
/// whose label already is the date.
String? dayDetail(DateTime day, {DateTime? today}) {
  final date = '${day.day} ${_months[day.month - 1]} ${day.year}';
  return dayLabel(day, today: today) == date ? null : date;
}

/// A video length such as "0:07", "3:05" or "1:02:03".
String formatDuration(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
  }
  return '$minutes:$seconds';
}
