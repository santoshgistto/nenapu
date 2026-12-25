import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:nenapu/src/library/timeline.dart';
import 'package:nenapu/src/library/timeline_controller.dart';
import 'package:nenapu/src/library/timeline_layout.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_server.dart';
import '../signed_in.dart';

final _anyAsset = Asset.fromRecord(
  RecordModel.fromJson(
    FakeServer.assetJson('any', takenAt: '2024-03-20 12:00:00.000Z'),
  ),
);

/// Days with few photos share a row in wide windows.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// One day for each of [counts], newest first.
  FakeServer library(List<int> counts) => FakeServer()
    ..assets.addAll([
      for (final (day, count) in counts.indexed)
        for (var i = 0; i < count; i++)
          FakeServer.assetJson(
            'd$day-$i',
            takenAt:
                '2024-03-${20 - day} 12:${59 - i ~/ 2}:${40 - i % 2 * 30}.000Z',
          ),
    ]);

  Finder tile(String id) => find.byKey(ValueKey('tile-$id'));

  List<List<int>> packed(List<int> counts, {int columns = 6}) => [
    for (final row in sideBySide([
      for (final count in counts)
        TimelineSection(
          day: DateTime(2024),
          assets: List.filled(
            count,
            // Only the number of them matters here.
            _anyAsset,
          ),
        ),
    ], columns))
      [for (final section in row) section.assets.length],
  ];

  test('days share a row while they fit', () {
    expect(packed([2, 1, 3, 1]), [
      [2, 1, 3],
      [1],
    ]);
    expect(packed([7, 1, 1]), [
      [7],
      [1, 1],
    ]);
    expect(packed([1, 12, 2]), [
      [1],
      [12],
      [2],
    ]);
    expect(packed([6, 6]), [
      [6],
      [6],
    ]);
    expect(packed([]), isEmpty);
  });

  testWidgets('each day has its heading above its own photos', (t) async {
    await pumpSignedInApp(
      t,
      library([2, 1, 3, 8]),
      window: const Size(1360, 900),
    );
    final first = t.getRect(tile('d0-0'));
    for (final (id, heading) in [
      ('d0-0', '20 March 2024'),
      // Room for one photo only.
      ('d1-0', '19 Mar 2024'),
      ('d2-0', '18 March 2024'),
    ]) {
      expect(t.getRect(tile(id)).top, first.top, reason: id);
      expect(
        t.getTopLeft(find.text(heading)).dx,
        moreOrLessEquals(t.getRect(tile(id)).left, epsilon: 0.5),
        reason: heading,
      );
    }
    // Days are further apart than photos of one day, and still fit.
    final apart = t.getRect(tile('d0-1')).left - first.right;
    expect(
      t.getRect(tile('d1-0')).left - t.getRect(tile('d0-1')).right,
      greaterThan(apart + 15),
    );
    expect(
      t.getRect(tile('d2-2')).right,
      lessThanOrEqualTo(t.getRect(tile('d3-5')).right + 0.01),
    );
    expect(t.getRect(tile('d3-0')).top, greaterThan(first.bottom));
    expect(t.getRect(tile('d3-0')).left, first.left);
  });

  testWidgets('a phone gives every day its own row', (t) async {
    await pumpSignedInApp(t, library([1, 1]));
    expect(
      t.getRect(tile('d1-0')).top,
      greaterThan(t.getRect(tile('d0-0')).bottom),
    );
    expect(t.getRect(tile('d0-0')).left, 0);
  });

  testWidgets('large text keeps days apart', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpSignedInApp(t, library([1, 1]), window: const Size(1360, 900));
    expect(
      t.getRect(tile('d1-0')).top,
      greaterThan(t.getRect(tile('d0-0')).bottom),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('photos keep the same margin on both sides', (t) async {
    await pumpSignedInApp(t, library([30]), window: const Size(1360, 900));
    final panel = t.getRect(find.byType(CustomScrollView));
    final heading = t.getRect(find.text('20 March 2024'));
    expect(t.getRect(tile('d0-0')).left, heading.left);
    expect(t.getRect(tile('d0-0')).left - panel.left, 16);
    final columns = photoColumns(1360, small: false);
    expect(panel.right - t.getRect(tile('d0-${columns - 1}')).right, 16);
  });

  testWidgets('photos on screen stay when a shared row changes', (t) async {
    final server = library([3, 2, 1, 90]);
    final c = await pumpSignedInApp(t, server, window: const Size(1360, 700));
    await t.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await t.pumpAndSettle();
    final before = t.getRect(tile('d3-40'));
    // The third day no longer fits beside the others.
    server.assets.add(
      FakeServer.assetJson('late', takenAt: '2024-03-19 11:00:00.000Z'),
    );
    await c.read(timelineControllerProvider.notifier).refresh();
    await t.pumpAndSettle();
    expect(t.getRect(tile('d3-40')).top, moreOrLessEquals(before.top));
    await t.fling(find.byType(CustomScrollView), const Offset(0, 900), 9000);
    await t.pumpAndSettle();
    expect(
      t.getRect(tile('d2-0')).top,
      greaterThan(t.getRect(tile('late')).bottom),
    );
  });
}
