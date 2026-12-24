import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/library/asset_repository.dart';
import 'package:nenapu/src/library/timeline_controller.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_server.dart';
import '../signed_in.dart';

/// Midday in the middle of months, so any time zone agrees.
FakeServer _library() => FakeServer()
  ..assets.addAll([
    for (final (id, date) in [
      ('n1', '2024-03-20'),
      ('n2', '2024-03-10'),
      ('n3', '2024-01-15'),
      ('m1', '2021-07-15'),
      ('m2', '2021-07-14'),
      ('o1', '2019-05-15'),
    ])
      FakeServer.assetJson(id, takenAt: '$date 12:00:00.000Z'),
  ]);

Finder _tile(String id) => find.byKey(ValueKey('tile-$id')).hitTestable();

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> _year(WidgetTester t, String year) async {
  await _tap(t, find.text('Years'));
  await _tap(t, find.widgetWithText(AlbumCard, year));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Months has one heading for a month', (t) async {
    await pumpSignedInApp(t, _library());
    expect(find.text('20 March 2024'), findsOneWidget);
    await _tap(t, find.text('Months'));
    expect(find.text('20 March 2024'), findsNothing);
    expect(find.text('March 2024'), findsOneWidget);
    expect(find.text('January 2024'), findsOneWidget);
    expect(t.getCenter(_tile('n1')).dy, t.getCenter(_tile('n2')).dy);
    await _tap(t, find.text('Days'));
    expect(find.text('20 March 2024'), findsOneWidget);
  });

  testWidgets('Years shows each with its count', (t) async {
    await pumpSignedInApp(t, _library());
    await _tap(t, find.text('Years'));
    for (final (year, count) in [
      ('2024', '3 items'),
      ('2021', '2 items'),
      ('2019', '1 item'),
    ]) {
      final card = find.widgetWithText(AlbumCard, year);
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text(count)),
        findsOneWidget,
      );
    }
  });

  testWidgets('a year opens its months, and there is a way back', (t) async {
    await pumpSignedInApp(t, _library());
    await _year(t, '2021');
    expect(find.text('July 2021'), findsOneWidget);
    expect(_tile('m1'), findsOneWidget);
    expect(_tile('o1'), findsOneWidget);
    expect(_tile('n1'), findsNothing);

    await _tap(t, find.text('Back to newest'));
    expect(_tile('n1'), findsOneWidget);
    expect(find.text('Back to newest'), findsNothing);
  });

  testWidgets('the newest year is simply the newest photos', (t) async {
    await pumpSignedInApp(t, _library());
    await _year(t, '2024');
    expect(_tile('n1'), findsOneWidget);
    expect(find.text('Back to newest'), findsNothing);
  });

  testWidgets('Back returns to the newest before leaving', (t) async {
    final c = await pumpSignedInApp(t, _library());
    await _year(t, '2021');
    await t.longPress(_tile('m1'));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('1 selected'), findsNothing);
    expect(_tile('m1'), findsOneWidget);
    expect(_tile('n1'), findsNothing);

    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(_tile('n1'), findsOneWidget);
    expect(c.read(routerProvider).state.uri.path, Routes.timeline);
  });

  testWidgets('a photo deleted from an old year is gone from both', (t) async {
    final c = await pumpSignedInApp(t, _library());
    await _year(t, '2021');
    await _tap(t, _tile('m1'));
    await _tap(t, find.byTooltip('Delete'));
    await _tap(t, find.widgetWithText(FilledButton, 'Delete'));
    expect(_tile('m1'), findsNothing);
    expect(_tile('m2'), findsOneWidget);
    expect([
      for (final a in c.read(timelineControllerProvider).value!.assets) a.id,
    ], isNot(contains('m1')));
  });

  testWidgets('Albums still picks from the whole library', (t) async {
    final c = await pumpSignedInApp(t, _library());
    await _year(t, '2019');
    expect(c.read(timelineControllerProvider).value!.assets.first.id, 'n1');
  });

  testWidgets('says so when the years cannot be loaded', (t) async {
    final server = _library();
    await pumpSignedInApp(t, server);
    server.reachable = false;
    await _tap(t, find.text('Years'));
    expect(find.text("Couldn't load your years"), findsOneWidget);
    server.reachable = true;
    await _tap(t, find.text('Try again'));
    expect(find.widgetWithText(AlbumCard, '2021'), findsOneWidget);
  });

  testWidgets('an older server offers no Years', (t) async {
    await pumpSignedInApp(t, _library()..knowsFavorites = false);
    expect(find.text('Months'), findsOneWidget);
    expect(find.text('Years'), findsNothing);
  });

  for (final width in [320.0, 390.0, 1360.0]) {
    testWidgets('fits $width wide with large text', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpSignedInApp(t, _library(), window: Size(width, 800));
      await _tap(t, find.text('Years'));
      expect(t.takeException(), isNull);
    });
  }

  test('photos without a date go by when they were uploaded', () async {
    final server = FakeServer();
    final c = signedInContainer(server);
    await c.read(assetRepositoryProvider).list(before: DateTime.utc(2022));
    final filter = server.requests.last.url.queryParameters['filter']!;
    expect(
      filter.replaceAll('"', "'"),
      "(taken_at != '' && taken_at < '2022-01-01 00:00:00.000Z') || "
      "(taken_at = '' && created < '2022-01-01 00:00:00.000Z')",
    );
  });
}
