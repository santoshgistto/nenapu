import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/favorites/favorite_marks.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'find_napi.dart';
import 'fake_server.dart';
import 'signed_in.dart';

FakeServer _library(int count, {Set<int> favorites = const {}}) =>
    FakeServer()
      ..assets.addAll([
        for (var i = 0; i < count; i++)
          FakeServer.assetJson(
            'a$i',
            takenAt: '2024-03-${20 - i} 10:00:00.000Z',
            favorite: favorites.contains(i),
          ),
      ]);

/// Tiles in the section on screen; the others are kept, but hidden.
Finder _tile(String id) => find.byKey(ValueKey('tile-$id')).hitTestable();

bool _hearted(WidgetTester t, String id) =>
    t.widget<PhotoTile>(_tile(id)).favorite;

bool _stored(FakeServer server, String id) =>
    server.assets.firstWhere((a) => a['id'] == id)['favorite'] as bool;

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.tap(finder);
  await t.pumpAndSettle();
}

Finder get _section => find.descendant(
  of: find.byType(NavigationBar),
  matching: find.text('Favorites'),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the heart in the viewer marks a photo everywhere', (t) async {
    final server = _library(3);
    await pumpSignedInApp(t, server);
    await _tap(t, _tile('a1'));
    expect(find.byIcon(Icons.favorite_border), findsWidgets);

    await _tap(t, find.byTooltip('Favorite'));
    expect(_stored(server, 'a1'), isTrue);
    expect(find.byTooltip('Remove from favorites'), findsOneWidget);

    await _tap(t, find.byTooltip('Back'));
    expect(_hearted(t, 'a1'), isTrue);
    expect(_hearted(t, 'a0'), isFalse);

    await _tap(t, _section);
    expect(_tile('a1'), findsOneWidget);
    expect(_tile('a0'), findsNothing);
  });

  testWidgets('a mark that cannot be saved is taken back', (t) async {
    final server = _library(1)..refusesChanges = true;
    await pumpSignedInApp(t, server);
    await _tap(t, _tile('a0'));
    await _tap(t, find.byTooltip('Favorite'));
    expect(
      find.text("Couldn't change your favorites. Try again."),
      findsOneWidget,
    );
    expect(find.byTooltip('Favorite'), findsOneWidget);
  });

  testWidgets('a photo leaves Favorites when it is unmarked', (t) async {
    await pumpSignedInApp(t, _library(4, favorites: {1, 3}));
    await _tap(t, _section);
    expect(_tile('a1'), findsOneWidget);
    expect(_tile('a3'), findsOneWidget);

    await _tap(t, _tile('a1'));
    await _tap(t, find.byTooltip('Remove from favorites'));
    // Still on screen, so it can be marked again.
    expect(find.byTooltip('Favorite'), findsOneWidget);
    await _tap(t, find.byTooltip('Back'));
    expect(_tile('a1'), findsNothing);
    expect(_tile('a3'), findsOneWidget);
  });

  testWidgets('newly marked photos take their place by date', (t) async {
    await pumpSignedInApp(t, _library(4, favorites: {1, 3}));
    await _tap(t, _section);
    await _tap(
      t,
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Photos'),
      ),
    );
    await _tap(t, _tile('a2'));
    await _tap(t, find.byTooltip('Favorite'));
    await _tap(t, find.byTooltip('Back'));
    await _tap(t, _section);
    final x = [
      for (final id in ['a1', 'a2', 'a3']) t.getCenter(_tile(id)).dx,
    ];
    expect(x, [...x]..sort());
  });

  testWidgets('a photo deleted in the viewer is gone from Favorites', (
    t,
  ) async {
    await pumpSignedInApp(t, _library(3, favorites: {0, 1}));
    await _tap(t, _section);
    await _tap(t, _tile('a0'));
    await _tap(t, find.byTooltip('Delete'));
    await _tap(t, find.widgetWithText(FilledButton, 'Delete'));
    expect(_tile('a0'), findsNothing);
    expect(_tile('a1'), findsOneWidget);
  });

  testWidgets('without any, it says how to add one', (t) async {
    await pumpSignedInApp(t, _library(2));
    await _tap(t, _section);
    expect(find.text('No favorites yet'), findsOneWidget);
    expect(find.byNapi(NapiPose.favorite), findsOneWidget);
    expect(
      find.text('Tap the heart on a photo to keep it here.'),
      findsOneWidget,
    );
  });

  testWidgets('says so when they cannot be loaded, and tries again', (t) async {
    final server = _library(2, favorites: {0});
    await pumpSignedInApp(t, server);
    server.reachable = false;
    await _tap(t, _section);
    expect(find.text("Couldn't load your favorites"), findsOneWidget);
    server.reachable = true;
    await _tap(t, find.text('Try again'));
    expect(_tile('a0'), findsOneWidget);
  });

  testWidgets('several can be marked and unmarked together', (t) async {
    final server = _library(4, favorites: {0});
    await pumpSignedInApp(t, server);
    await t.longPress(_tile('a0'));
    await t.pumpAndSettle();
    await _tap(t, _tile('a1'));
    await _tap(t, find.byTooltip('Add to favorites'));
    expect(_hearted(t, 'a0'), isTrue);
    expect(_hearted(t, 'a1'), isTrue);
    expect(find.text('2 selected'), findsNothing);

    await t.longPress(_tile('a0'));
    await t.pumpAndSettle();
    await _tap(t, _tile('a1'));
    await _tap(t, find.byTooltip('Remove from favorites'));
    expect(_stored(server, 'a0'), isFalse);
    expect(_stored(server, 'a1'), isFalse);
  });

  testWidgets('an older server shows nothing of it', (t) async {
    await pumpSignedInApp(t, _library(2)..knowsFavorites = false);
    expect(_section, findsNothing);
    await t.longPress(_tile('a0'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Add to album'), findsOneWidget);
    expect(find.byTooltip('Add to favorites'), findsNothing);
    await _tap(t, find.byTooltip('Stop selecting'));
    await _tap(t, _tile('a0'));
    expect(find.byTooltip('Favorite'), findsNothing);
  });

  testWidgets('its address opens it', (t) async {
    final c = await pumpSignedInApp(t, _library(2, favorites: {1}));
    c.read(routerProvider).go(Routes.favorites);
    await t.pumpAndSettle();
    expect(_tile('a1'), findsOneWidget);
    expect(_tile('a0'), findsNothing);
  });

  test('a change made on another device wins once it is loaded', () async {
    final server = _library(1);
    final c = signedInContainer(server);
    final sub = c.listen(favoriteMarksProvider, (_, _) {});
    addTearDown(sub.close);
    Asset asset(String updated) => Asset.fromRecord(
      RecordModel.fromJson({...server.assets.single, 'updated': updated}),
    );
    final before = asset('2026-12-21 08:00:00.000Z');
    await c.read(favoriteMarksProvider.notifier).mark(before, true);
    expect(c.read(favoriteMarksProvider).of(before), isTrue);

    final unmarkedElsewhere = Asset.fromRecord(
      RecordModel.fromJson({
        ...server.assets.single,
        'favorite': false,
        'updated': '2026-12-24 10:00:00.000Z',
      }),
    );
    expect(c.read(favoriteMarksProvider).of(unmarkedElsewhere), isFalse);
  });
}
