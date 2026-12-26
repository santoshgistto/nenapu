import 'dart:math';

import 'asset.dart';
import 'timeline.dart';

/// Puts [sections] that are short next to each other, as long as they fit
/// in one row of [columns] photos.
List<List<TimelineSection>> sideBySide(
  List<TimelineSection> sections,
  int columns,
) {
  final rows = <List<TimelineSection>>[];
  var used = 0;
  for (final section in sections) {
    final count = section.assets.length;
    if (rows.isNotEmpty && used + count <= columns) {
      rows.last.add(section);
      used += count;
    } else {
      rows.add([section]);
      used = count;
    }
  }
  return rows;
}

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
    this.shared = false,
    this.above = 0,
  }) {
    final usual = (width - gap * (columns - 1)) / columns;
    final rows = shared
        ? sideBySide(sections, columns)
        : [
            for (final section in sections) [section],
          ];
    var top = above;
    for (final row in rows) {
      final block = TimelineBlock._(row, usual: usual, width: width, gap: gap);
      blocks.add(block);
      top += headerHeight;
      final TimelineBlock(:assets, :tile) = block;
      for (final (index, asset) in assets.indexed) {
        final assetTop = top + (index ~/ columns) * (tile + gap);
        _spans[asset.id] = (assetTop, assetTop + tile);
      }
      final lines = (assets.length / columns).ceil();
      top += lines * tile + (lines - 1) * gap;
    }
  }

  final List<TimelineSection> sections;

  /// Whether short sections share a row.
  final bool shared;

  /// The room something else takes before the first section.
  final double above;

  final blocks = <TimelineBlock>[];
  final double width;
  final int columns;
  final double gap;
  final double headerHeight;

  /// Top and bottom by asset id, in timeline order.
  final _spans = <String, (double, double)>{};

  /// Whether this still describes [sections] at this size.
  bool isFor(
    List<TimelineSection> sections,
    double width,
    int columns, {
    required bool shared,
    double above = 0,
  }) =>
      identical(sections, this.sections) &&
      width == this.width &&
      columns == this.columns &&
      shared == this.shared &&
      above == this.above;

  /// The scroll position in [after] that shows the same photos as
  /// [offset] does here. When the first one on screen is gone, the next
  /// one that is still there takes its place.
  double samePlace(double offset, TimelineLayout after) {
    for (final MapEntry(key: id, value: (top, bottom)) in _spans.entries) {
      if (bottom <= offset + headerHeight) continue;
      final now = after._spans[id];
      if (now != null) return max(0, now.$1 + (offset - top));
    }
    return offset;
  }
}

/// One section, or the short ones that share a row, under one line of
/// headings.
class TimelineBlock {
  TimelineBlock._(
    this.sections, {
    required double usual,
    required double width,
    required this.gap,
  }) : assets = [for (final section in sections) ...section.assets] {
    final between = sections.length - 1;
    // A full row makes room for the space between days by itself.
    tile = between == 0
        ? usual
        : min(
            usual,
            (width - gap * (assets.length - 1) - daySpace * between) /
                assets.length,
          );
  }

  /// Between days on one row, on top of the usual gap.
  static const daySpace = 20.0;

  final List<TimelineSection> sections;

  /// Those of all [sections].
  final List<Asset> assets;
  final double gap;

  /// The side of a photo.
  late final double tile;

  bool get isShared => sections.length > 1;

  /// From the start of [section] to the start of the one beside it.
  double widthOf(TimelineSection section) =>
      section.assets.length * (tile + gap) + daySpace;
}
