import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/library/timeline_controller.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu/src/trash/trash_screen.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_server.dart';
import '../signed_in.dart';

final _now = DateTime.utc(2026, 12, 25, 12);

/// One photo in the library, and [count] in the trash, t0 deleted last.
/// They were deleted 6 days apart.
FakeServer _server(int count, {double apart = 6}) => FakeServer()
  ..assets.add(FakeServer.assetJson('a0', takenAt: '2024-03-20 12:00:00.000Z'))
  ..trash.addAll([
    for (var i = 0; i < count; i++)
      {
        ...FakeServer.assetJson(
          't$i',
          kind: i == 1 ? 'video' : 'photo',
          duration: i == 1 ? 75 : 0,
          takenAt: DateTime.utc(
            2024,
            3,
            10,
          ).subtract(Duration(days: i)).toIso8601String(),
        ),
        'trashed_at': _now
            .subtract(Duration(hours: (24 * apart * i).round(), minutes: 5))
            .toIso8601String(),
      },
  ]);

Finder _tile(String id) => find.byKey(ValueKey('trash-$id'));

List<String> _shown() => [
  for (final element in find.byType(PhotoTile).evaluate())
    if ((element.widget.key! as ValueKey<String>).value case final key
        when key.startsWith('trash-'))
      key.substring(6),
];

Future<void> _tap(WidgetTester t, Finder what) async {
  await t.tap(what);
  await t.pumpAndSettle();
}

Future<ProviderContainer> _open(
  WidgetTester t,
  FakeServer server, {
  Size window = const Size(400, 800),
}) async {
  final c = await pumpSignedInApp(
    t,
    server,
    window: window,
    overrides: [trashClockProvider.overrideWithValue(() => _now)],
  );
  c.read(routerProvider).go(Routes.trash);
  for (var i = 0; i < 20; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
  return c;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Settings says how much there is, and leads there', (t) async {
    await pumpSignedInApp(t, _server(3), window: const Size(400, 1200));
    await _tap(t, find.byTooltip('Settings'));
    expect(find.text('3 photos, 12 MB'), findsOneWidget);
    await _tap(t, find.text('Trash'));
    expect(_shown(), ['t0', 't1', 't2']);
    expect(
      find.text(
        'Photos are deleted for good after 30 days. '
        'They still use 12 MB on your server.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('says how long each has left', (t) async {
    await _open(t, _server(6));
    for (final left in ['30', '24', '18', '12', '6']) {
      expect(find.text('$left days'), findsOneWidget);
    }
    expect(find.text('Today'), findsOneWidget);
    expect(
      t.getSemantics(_tile('t3')),
      matchesSemantics(
        label: 'Photo, deleted for good in 12 days',
        isButton: true,
        hasTapAction: true,
        hasLongPressAction: true,
        hasFocusAction: true,
        isFocusable: true,
      ),
    );
    expect(
      t.getSemantics(_tile('t1')).label,
      'Video, 1:15, deleted for good in 24 days',
    );
  });

  testWidgets('restoring brings them back to Photos', (t) async {
    final server = _server(4);
    final c = await _open(t, server);
    await _tap(t, _tile('t1'));
    await _tap(t, _tile('t3'));
    expect(find.text('2 selected'), findsOneWidget);
    await _tap(t, find.text('Restore'));
    expect(find.text('2 restored'), findsOneWidget);
    expect(_shown(), ['t0', 't2']);
    expect(
      c.read(timelineControllerProvider).requireValue.assets.map((a) => a.id),
      ['a0', 't1', 't3'],
    );
    expect(find.textContaining('8 MB'), findsOneWidget);
  });

  testWidgets('deleting forever asks first', (t) async {
    final server = _server(3);
    await _open(t, server);
    await _tap(t, _tile('t0'));
    await _tap(t, find.byTooltip('Delete forever'));
    expect(
      find.text(
        'Delete 1 photo forever? This cannot be undone. '
        'Copies on your phone stay there.',
      ),
      findsOneWidget,
    );
    await _tap(t, find.text('Cancel'));
    expect(server.trash, hasLength(3));
    expect(find.text('1 selected'), findsOneWidget);

    await _tap(t, find.byTooltip('Delete forever'));
    await _tap(t, find.widgetWithText(FilledButton, 'Delete forever'));
    expect(_shown(), ['t1', 't2']);
    expect(server.trash, hasLength(2));
    expect(server.assets, hasLength(1));
  });

  testWidgets('emptying asks first, and goes on until all is gone', (t) async {
    final server = _server(3)..deletesAtOnce = 2;
    await _open(t, server);
    await _tap(t, find.byTooltip('Trash options'));
    await _tap(t, find.text('Empty trash'));
    expect(find.textContaining('Delete 3 photos forever?'), findsOneWidget);
    await _tap(t, find.text('Cancel'));
    expect(server.trash, hasLength(3));

    await _tap(t, find.byTooltip('Trash options'));
    await _tap(t, find.text('Empty trash'));
    await _tap(t, find.widgetWithText(FilledButton, 'Delete forever'));
    expect(server.trash, isEmpty);
    expect(find.text('Trash is empty'), findsOneWidget);
    expect(find.byTooltip('Trash options'), findsNothing);
  });

  testWidgets('emptying spares what is deleted meanwhile', (t) async {
    final server = _server(3);
    await _open(t, server);
    await _tap(t, find.byTooltip('Trash options'));
    await _tap(t, find.text('Empty trash'));
    server.trash.insert(0, {
      ...server.assets.removeAt(0),
      'trashed_at': _now.add(const Duration(minutes: 1)).toIso8601String(),
    });
    await _tap(t, find.widgetWithText(FilledButton, 'Delete forever'));
    expect(_shown(), ['a0']);
  });

  testWidgets('deleting many goes on when the server stops for breath', (
    t,
  ) async {
    final server = _server(5)..deletesAtOnce = 2;
    await _open(t, server);
    for (final id in ['t0', 't1', 't2', 't3']) {
      await _tap(t, _tile(id));
    }
    await _tap(t, find.byTooltip('Delete forever'));
    await _tap(t, find.widgetWithText(FilledButton, 'Delete forever'));
    expect(server.trash.single['id'], 't4');
    expect(_shown(), ['t4']);
  });

  testWidgets('a failure says so and keeps them', (t) async {
    final server = _server(3)..trashFailsAfter = 0;
    await _open(t, server);
    await _tap(t, _tile('t0'));
    await _tap(t, find.text('Restore'));
    expect(
      find.text("Couldn't restore everything. Try again."),
      findsOneWidget,
    );
    expect(find.text('1 selected'), findsOneWidget);
    await _tap(t, find.byTooltip('Delete forever'));
    await _tap(t, find.widgetWithText(FilledButton, 'Delete forever'));
    expect(find.text("Couldn't delete everything. Try again."), findsOneWidget);
    expect(_shown(), hasLength(3));
  });

  testWidgets('Undo works while the trash is open', (t) async {
    final server = _server(1)
      ..assets.add(
        FakeServer.assetJson('a1', takenAt: '2024-03-19 12:00:00.000Z'),
      );
    final c = await pumpSignedInApp(t, server);
    await t.longPress(find.byKey(const ValueKey('tile-a1')));
    await t.pumpAndSettle();
    await _tap(t, find.byTooltip('Delete'));
    c.read(routerProvider).go(Routes.trash);
    await t.pumpAndSettle();
    expect(_shown(), ['a1', 't0']);
    await _tap(t, find.text('Undo'));
    expect(_shown(), ['t0']);
  });

  testWidgets('loads on while scrolling, also after some have left', (t) async {
    final server = _server(450, apart: 0.01);
    await _open(t, server);
    await _tapWhileLoading(t, _tile('t0'));
    await _tapWhileLoading(t, _tile('t1'));
    await _tapWhileLoading(t, find.text('Restore'));
    await t.scrollUntilVisible(
      _tile('t449'),
      3000,
      scrollable: find.byType(Scrollable).last,
    );
    await t.pumpAndSettle();
    expect(_shown().last, 't449');
  });

  testWidgets('without the server', (t) async {
    final server = _server(2);
    final c = await pumpSignedInApp(t, server);
    server.reachable = false;
    c.read(routerProvider).go(Routes.trash);
    await t.pumpAndSettle();
    expect(find.text("Couldn't load the trash"), findsOneWidget);
    server.reachable = true;
    await _tap(t, find.text('Try again'));
    expect(_shown(), hasLength(2));
  });

  testWidgets('an older server has none', (t) async {
    final server = _server(0)..knowsTrash = false;
    final c = await pumpSignedInApp(t, server, window: const Size(400, 1200));
    await _tap(t, find.byTooltip('Settings'));
    expect(find.text('Trash'), findsNothing);
    c.read(routerProvider).go(Routes.trash);
    await t.pumpAndSettle();
    expect(find.text('Your server has no trash yet'), findsOneWidget);
  });

  testWidgets('a wide window lists it among the settings', (t) async {
    await _open(t, _server(3), window: const Size(1360, 800));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('settings sections')),
        matching: find.text('Trash'),
      ),
      findsOneWidget,
    );
    await _tap(t, _tile('t0'));
    expect(find.text('1 selected'), findsOneWidget);
  });

  for (final window in const [
    Size(390, 800),
    Size(900, 800),
    Size(1360, 900),
  ]) {
    for (final dark in [false, true]) {
      testWidgets('fits $window, dark: $dark, at 200% text', (t) async {
        t.platformDispatcher
          ..textScaleFactorTestValue = 2
          ..platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
        addTearDown(t.platformDispatcher.clearAllTestValues);
        await _open(t, _server(5), window: window);
        await _tap(t, _tile('t0'));
        expect(t.takeException(), isNull);
        expect(find.text('Restore').hitTestable(), findsOneWidget);
      });
    }
  }
}

/// With a spinner on screen nothing ever settles.
Future<void> _tapWhileLoading(WidgetTester t, Finder what) async {
  await t.tap(what);
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
