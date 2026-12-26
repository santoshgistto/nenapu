import 'package:pocketbase/pocketbase.dart' show RecordModel;

import '../library/asset.dart';
import '../library/timeline.dart' show monthName;

enum MemoryKind {
  /// The same date in an earlier year.
  day,

  /// The days around it, when the day itself has few photos.
  week,
}

/// A few photos from an earlier time, chosen by the server.
class Memory {
  const Memory({
    required this.kind,
    required this.from,
    required this.to,
    required this.total,
    required this.coverId,
    required this.assets,
  });

  /// Null for a kind that this version does not know.
  static Memory? fromJson(Map<String, dynamic> json) {
    final kind = MemoryKind.values.asNameMap()[json['kind']];
    if (kind == null) return null;
    return Memory(
      kind: kind,
      from: DateTime.parse('${json['from']}T00:00:00Z'),
      to: DateTime.parse('${json['to']}T00:00:00Z'),
      total: json['total'] as int,
      coverId: json['cover'] as String,
      assets: [
        for (final item in json['assets'] as List)
          Asset.fromRecord(RecordModel.fromJson(item as Map<String, dynamic>)),
      ],
    );
  }

  final MemoryKind kind;

  /// The first and the last day, as midnight UTC.
  final DateTime from;
  final DateTime to;

  /// How many photos these were chosen from.
  final int total;
  final String coverId;

  /// Oldest first.
  final List<Asset> assets;

  /// Tells one memory from another.
  String get key => '${kind.name} ${_day(from)} ${_day(to)}';

  /// The photo to show for all of them. Another when it was deleted, a
  /// video only when there is nothing else.
  Asset get cover {
    for (final asset in assets) {
      if (asset.id == coverId) return asset;
    }
    for (final asset in assets) {
      if (asset.kind == AssetKind.photo) return asset;
    }
    return assets.first;
  }

  Memory without(Set<String> ids) => Memory(
    kind: kind,
    from: from,
    to: to,
    total: total,
    coverId: coverId,
    assets: [
      for (final asset in assets)
        if (!ids.contains(asset.id)) asset,
    ],
  );
}

/// Such as "2026-12-25", for the server.
String dayParameter(DateTime day) => _day(day);

String _day(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// Such as "2 years ago", seen from [today].
String memoryTitle(Memory memory, DateTime today) {
  // A week over New Year belongs to the year of the day in its middle.
  final middle = memory.from.add(memory.to.difference(memory.from) ~/ 2);
  final years = today.year - middle.year;
  final ago = years == 1 ? '1 year ago' : '$years years ago';
  return switch (memory.kind) {
    MemoryKind.day => ago,
    MemoryKind.week => 'This week, $ago',
  };
}

/// Such as "25 December 2024" or "22–28 December 2024".
String memoryDates(Memory memory) {
  final Memory(:from, :to) = memory;
  final end = '${to.day} ${monthName(to.month)} ${to.year}';
  if (from == to) return end;
  if (from.year != to.year) {
    return '${from.day} ${monthName(from.month)} ${from.year} – $end';
  }
  if (from.month != to.month) {
    return '${from.day} ${monthName(from.month)} – $end';
  }
  return '${from.day}–$end';
}

/// What a screen reader says: "2 years ago, 25 December 2024, 9 photos".
String memoryLabel(Memory memory, DateTime today) {
  final count = memory.assets.length;
  return '${memoryTitle(memory, today)}, ${memoryDates(memory)}, '
      '${count == 1 ? '1 photo' : '$count photos'}';
}
