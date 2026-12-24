import 'timeline.dart';

/// Where each photo sits in the timeline's scroll, worked out without
/// drawing it. Used to keep the photos on screen still when others are
/// added or removed above them.
class TimelineLayout {
  TimelineLayout({
    required this.sections,
    required this.width,
    required this.columns,
    required this.gap,
    required this.headerHeight,
  }) : _tile = (width - gap * (columns - 1)) / columns {
    var top = 0.0;
    for (final section in sections) {
      top += headerHeight;
      for (final (index, asset) in section.assets.indexed) {
        _tops[asset.id] = top + (index ~/ columns) * (_tile + gap);
      }
      final rows = (section.assets.length / columns).ceil();
      top += rows * _tile + (rows - 1) * gap;
    }
  }

  final List<TimelineSection> sections;
  final double width;
  final int columns;
  final double gap;
  final double headerHeight;
  final double _tile;

  /// By asset id, in timeline order.
  final _tops = <String, double>{};

  /// Whether this still describes [sections] at this size.
  bool isFor(List<TimelineSection> sections, double width, int columns) =>
      identical(sections, this.sections) &&
      width == this.width &&
      columns == this.columns;

  /// The scroll position in [after] that shows the same photos as
  /// [offset] does here. When the first one on screen is gone, the next
  /// one that is still there takes its place.
  double samePlace(double offset, TimelineLayout after) {
    for (final MapEntry(key: id, value: top) in _tops.entries) {
      if (top + _tile <= offset + headerHeight) continue;
      final now = after._tops[id];
      if (now != null) return now + (offset - top);
    }
    return offset;
  }
}
