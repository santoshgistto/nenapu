import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/memories/memories.dart';
import 'package:nenapu/src/memories/memory.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu/src/viewer/viewer_screen.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_server.dart';
import '../signed_in.dart';

/// Twenty days of three photos, a0 the newest, and older ones that only
/// memories show: m0 to m2, and w0 to w2.
FakeServer _server() {
  final server = FakeServer();
  for (var i = 0; i < 60; i++) {
    server.assets.add(
      FakeServer.assetJson(
        'a$i',
        takenAt: DateTime.utc(
          2026,
          12,
          20,
          12,
        ).subtract(Duration(days: i ~/ 3, minutes: i)).toIso8601String(),
      ),
    );
  }
  for (final (id, day) in [('m', '2024-12-25'), ('w', '2021-12-24')]) {
    for (var i = 0; i < 3; i++) {
      server.assets.add(
        FakeServer.assetJson('$id$i', takenAt: '$day 1${9 - i}:00:00.000Z'),
      );
    }
  }
  return server
    ..addMemory('day', '2024-12-25', ['m2', 'm1', 'm0'], cover: 'm1')
    ..addMemory('week', '2021-12-22', ['w2', 'w1', 'w0'], to: '2021-12-28');
}

var _now = DateTime(2026, 12, 25, 9);

Future<ProviderContainer> _open(
  WidgetTester t,
  FakeServer server, {
  Size window = const Size(400, 800),
}) => pumpSignedInApp(
  t,
  server,
  window: window,
  overrides: [memoryClockProvider.overrideWithValue(() => _now)],
);

final _day = find.byKey(const ValueKey('memory day 2024-12-25 2024-12-25'));
final _week = find.byKey(const ValueKey('memory week 2021-12-22 2021-12-28'));

Finder _tile(String id) => find.byKey(ValueKey('tile-$id'));

Future<void> _tap(WidgetTester t, Finder what) async {
  await t.tap(what);
  await t.pumpAndSettle();
}

Finder _options(Finder card) =>
    find.descendant(of: card, matching: find.byTooltip('Memory options'));

Memory _memory(MemoryKind kind, DateTime from, DateTime to) => Memory(
  kind: kind,
  from: from,
  to: to,
  total: 3,
  coverId: '',
  assets: const [],
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _now = DateTime(2026, 12, 25, 9);
  });

  test('titles and dates', () {
    final today = DateTime(2026, 1, 1);
    final day = _memory(MemoryKind.day, DateTime.utc(2025), DateTime.utc(2025));
    expect(memoryTitle(day, today), '1 year ago');
    expect(memoryDates(day), '1 January 2025');
    final week = _memory(
      MemoryKind.week,
      DateTime.utc(2023, 12, 29),
      DateTime.utc(2024, 1, 4),
    );
    expect(memoryTitle(week, today), 'This week, 2 years ago');
    expect(memoryDates(week), '29 December 2023 – 4 January 2024');
    expect(
      memoryDates(
        _memory(
          MemoryKind.week,
          DateTime.utc(2024, 2, 27),
          DateTime.utc(2024, 3, 4),
        ),
      ),
      '27 February – 4 March 2024',
    );
  });

  test('a kind from a newer server is left out', () {
    expect(Memory.fromJson({'kind': 'trip'}), isNull);
  });

  testWidgets('above the days, with what a screen reader needs', (t) async {
    final server = _server();
    await _open(t, server);
    expect(find.text('2 years ago'), findsOneWidget);
    expect(find.text('This week,\n5 years ago'), findsOneWidget);
    expect(find.text('22–28 December 2021'), findsOneWidget);
    expect(t.getTopLeft(_day).dy, lessThan(t.getTopLeft(_tile('a0')).dy));
    expect(
      find.bySemanticsLabel('2 years ago, 25 December 2024, 3 photos'),
      findsOneWidget,
    );
    final asked = server.requests.lastWhere(
      (r) => r.url.path.endsWith('/memories'),
    );
    expect(asked.url.queryParameters, {
      'date': '2026-12-25',
      'offset': '${_now.timeZoneOffset.inMinutes}',
    });
  });

  testWidgets('a tap opens it, and swiping stays in it', (t) async {
    await _open(t, _server());
    await _tap(t, _day);
    expect(find.byKey(const ValueKey('viewer-page-m2')), findsOneWidget);
    for (final id in ['m1', 'm0', 'm0']) {
      await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey('viewer-page-$id')), findsOneWidget);
    }
  });

  testWidgets('the timeline does not wait, nor move once scrolled', (t) async {
    final server = _server()..hold = (r) => r.url.path.endsWith('/memories');
    await _open(t, server);
    expect(_tile('a0'), findsOneWidget);
    expect(_day, findsNothing);
    await t.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await t.pumpAndSettle();
    final seen = find.byType(PhotoTile).hitTestable().evaluate().first.widget;
    final before = t.getTopLeft(find.byKey(seen.key!));
    server.release();
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.byKey(seen.key!)), before);
    await t.fling(find.byType(CustomScrollView), const Offset(0, 3000), 5000);
    await t.pumpAndSettle();
    expect(_day, findsOneWidget);
  });

  testWidgets('no row without cards, or on an error', (t) async {
    for (final server in [
      _server()..memories.clear(),
      _server()..hold = (r) => r.url.path.endsWith('/memories'),
    ]) {
      await _open(t, server);
      expect(find.byType(MemoryCard), findsNothing);
      expect(t.getTopLeft(_tile('a0')).dy, lessThan(200));
      server.release();
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('what was sent away comes back from the settings', (t) async {
    final server = _server()..hiddenMemories['h1'] = '2024-12-25';
    final c = await _open(t, server);
    expect(_day, findsNothing);
    c.read(routerProvider).go(Routes.settings);
    await t.pumpAndSettle();
    await _tap(t, find.text('Show again'));
    await _tap(t, find.widgetWithText(FilledButton, 'Show again'));
    expect(find.text('Memories sent away'), findsNothing);
    c.read(routerProvider).go(Routes.timeline);
    await t.pumpAndSettle();
    expect(_day, findsOneWidget);
  });

  testWidgets('only among the days', (t) async {
    await _open(t, _server());
    await _tap(t, find.text('Months'));
    expect(find.byType(MemoryCard), findsNothing);
    await _tap(t, find.text('Days'));
    expect(_day, findsOneWidget);
  });

  group("Don't show this again", () {
    testWidgets('sends it away at once, and Undo brings it back', (t) async {
      final server = _server();
      await _open(t, server);
      await _tap(t, _options(_day));
      await _tap(t, find.text("Don't show this again"));
      expect(_day, findsNothing);
      expect(_week, findsOneWidget);
      expect(server.hiddenMemories.values, ['2024-12-25']);
      await _tap(t, find.text('Undo'));
      expect(server.hiddenMemories, isEmpty);
      expect(t.getTopLeft(_day).dx, lessThan(t.getTopLeft(_week).dx));
    });

    testWidgets('by a long press, down to the last one', (t) async {
      final server = _server();
      await _open(t, server);
      for (final card in [_day, _week]) {
        await t.longPress(card);
        await t.pumpAndSettle(kLongPressTimeout);
        await _tap(t, find.text("Don't show this again"));
      }
      expect(find.byType(MemoryCard), findsNothing);
      await _tap(t, find.text('Undo'));
      expect(_week, findsOneWidget);
    });

    testWidgets('a failure puts it back', (t) async {
      await _open(t, _server()..refusesHiding = true);
      await _tap(t, _options(_day));
      await _tap(t, find.text("Don't show this again"));
      expect(find.text("Couldn't save that. Try again."), findsOneWidget);
      expect(t.getTopLeft(_day).dx, lessThan(t.getTopLeft(_week).dx));
    });
  });

  testWidgets('deleted photos leave it, and the last takes it along', (
    t,
  ) async {
    await _open(t, _server());
    for (var left = 2; left >= 0; left--) {
      await _tap(t, _day);
      await _tap(t, find.byTooltip('Delete'));
      expect(find.byType(ViewerScreen), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('2 years ago.*$left photo')),
        left == 0 ? findsNothing : findsOneWidget,
      );
    }
    expect(_day, findsNothing);
    await _tap(t, find.text('Undo'));
    expect(_day, findsOneWidget);
  });

  testWidgets('another day has others', (t) async {
    final server = _server();
    await _open(t, server);
    void resume() {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
      }
    }

    int asked() =>
        server.requests.where((r) => r.url.path.endsWith('/memories')).length;
    resume();
    await t.pumpAndSettle();
    expect(asked(), 1, reason: 'the same day');
    _now = DateTime(2026, 12, 26, 8);
    server.memories.removeAt(0);
    resume();
    await t.pumpAndSettle();
    expect(asked(), 2);
    expect(_day, findsNothing);
    expect(_week, findsOneWidget);
  });

  group('a person', () {
    final amma = find.byKey(const ValueKey('memory person p1'));

    FakeServer withPerson({String name = 'Amma'}) => _server()
      ..addMemory(
        'person',
        '2021-12-22',
        ['w2', 'm1', 'a5'],
        to: '2026-12-19',
        person: (id: 'p1', name: name),
      );

    testWidgets('has a card, which opens', (t) async {
      await _open(t, withPerson(), window: const Size(900, 800));
      expect(find.text('Amma through the years'), findsOneWidget);
      expect(find.text('2021–2026'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Amma through the years, 2021–2026, 3 photos'),
        findsOneWidget,
      );
      await _tap(t, amma);
      expect(find.byKey(const ValueKey('viewer-page-w2')), findsOneWidget);
    });

    testWidgets('is sent away as a person, and comes back', (t) async {
      final server = withPerson();
      await _open(t, server, window: const Size(900, 800));
      await _tap(t, _options(amma));
      await _tap(t, find.text("Don't show this again"));
      expect(server.hiddenMemories.values, ['p1']);
      expect(amma, findsNothing);
      expect(_week, findsOneWidget, reason: 'has the same first day');
      expect(find.text("You won't see memories of Amma again"), findsOneWidget);
      await _tap(t, find.text('Undo'));
      expect(amma, findsOneWidget);
    });

    testWidgets('keeps a name with a comma, and fits a long one', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearAllTestValues);
      const name = 'Lakshmi, grandmother of Venkatanarasimharajuvaripeta';
      await _open(t, withPerson(name: name), window: const Size(1360, 900));
      expect(find.text('$name through the years'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    test('without the person it is not a card', () {
      expect(Memory.fromJson({'kind': 'person', 'person': null}), isNull);
    });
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
        await _open(t, _server(), window: window);
        expect(t.takeException(), isNull);
        expect(_day.hitTestable(), findsOneWidget);
      });
    }
  }
}
