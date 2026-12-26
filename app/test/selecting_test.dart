import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu/src/viewer/viewer_screen.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_server.dart';
import 'signed_in.dart';

/// Choosing several photos, and the size of the tiles.
FakeServer _library(int count) => FakeServer()
  ..assets.addAll([
    for (var i = 0; i < count; i++)
      FakeServer.assetJson(
        'a$i',
        takenAt: DateTime.utc(
          2024,
          3,
          20,
          12,
        ).subtract(Duration(hours: 6 * i)).toIso8601String(),
      ),
  ]);

Finder _tile(String id) => find.byKey(ValueKey('tile-$id'));

bool? _chosen(WidgetTester t, String id) =>
    t.widget<PhotoTile>(_tile(id)).chosen;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('selecting in Photos', () {
    testWidgets('a long press starts, taps go on, nothing opens', (t) async {
      await pumpSignedInApp(t, _library(6));
      await t.longPress(_tile('a1'));
      await t.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      expect(_chosen(t, 'a1'), isTrue);
      expect(_chosen(t, 'a0'), isFalse);

      await t.tap(_tile('a2'));
      await t.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      expect(find.byType(ViewerScreen), findsNothing);
    });

    testWidgets('undoing the last choice ends it', (t) async {
      await pumpSignedInApp(t, _library(6));
      await t.longPress(_tile('a1'));
      await t.pumpAndSettle();
      await t.tap(_tile('a1'));
      await t.pumpAndSettle();
      expect(find.text('Photos'), findsWidgets);
      expect(_chosen(t, 'a1'), isNull);
    });

    testWidgets('Back ends it before leaving', (t) async {
      final c = await pumpSignedInApp(t, _library(6));
      await t.longPress(_tile('a1'));
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('1 selected'), findsNothing);
      expect(c.read(routerProvider).state.uri.path, Routes.timeline);
    });

    testWidgets('adds what is chosen to an album', (t) async {
      final server = _library(6);
      final id = server.addAlbum('Trip')['id'] as String;
      server.addToAlbum(id, 'a1');
      await pumpSignedInApp(t, server);
      await t.longPress(_tile('a1'));
      await t.pumpAndSettle();
      await t.tap(_tile('a2'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Add to album'));
      await t.pumpAndSettle();
      await t.tap(find.text('Trip'));
      await t.pumpAndSettle();

      expect({for (final l in server.albumAssets) l['asset']}, {'a1', 'a2'});
      expect(find.text('Added 1 to Trip'), findsOneWidget);
      expect(find.text('2 selected'), findsNothing);
    });

    testWidgets('adds what is chosen to a new album', (t) async {
      final server = _library(3);
      await pumpSignedInApp(t, server);
      await t.longPress(_tile('a0'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Add to album'));
      await t.pumpAndSettle();
      await t.tap(find.text('New album'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Goa');
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'Create'));
      await t.pumpAndSettle();
      expect(server.albums.single['name'], 'Goa');
      expect(server.albumAssets.single['asset'], 'a0');
    });

    testWidgets('a failure keeps the choice, to try again', (t) async {
      final server = _library(3)..addAlbum('Trip');
      await pumpSignedInApp(t, server);
      await t.longPress(_tile('a0'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Add to album'));
      await t.pumpAndSettle();
      server.reachable = false;
      await t.tap(find.text('Trip'));
      await t.pumpAndSettle();
      expect(find.text("Couldn't add the photos. Try again."), findsOneWidget);
      expect(find.text('1 selected'), findsOneWidget);
    });

    testWidgets('without a trash, several cannot be deleted', (t) async {
      await pumpSignedInApp(t, _library(3)..knowsTrash = false);
      await t.longPress(_tile('a0'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Delete'), findsNothing);
    });
  });

  group('in an album', () {
    late FakeServer server;
    late String id;

    Future<ProviderContainer> open(WidgetTester t) async {
      server = _library(4);
      id = server.addAlbum('Trip')['id'] as String;
      for (final a in ['a0', 'a1', 'a2']) {
        server.addToAlbum(id, a);
      }
      final c = await pumpSignedInApp(t, server);
      c.read(routerProvider).go(Routes.album(id));
      await t.pumpAndSettle();
      return c;
    }

    testWidgets('takes several photos out', (t) async {
      await open(t);
      await t.longPress(_tile('a0'));
      await t.pumpAndSettle();
      await t.tap(_tile('a2'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Remove from album'));
      await t.pumpAndSettle();
      expect(server.albumAssets.map((l) => l['asset']), ['a1']);
      expect(server.assets, hasLength(4), reason: 'photos are kept');
      expect(find.text('Trip'), findsOneWidget);
    });

    testWidgets('rename and delete are in its menu', (t) async {
      final c = await open(t);
      await t.tap(find.byTooltip('Album options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Rename'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Goa');
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'Rename'));
      await t.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Goa'), findsOneWidget);

      await t.tap(find.byTooltip('Album options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Delete'));
      await t.pumpAndSettle();
      expect(server.albums, isEmpty);
      expect(c.read(routerProvider).state.uri.path, Routes.albums);
      expect(find.text('No albums yet'), findsOneWidget);
    });
  });

  testWidgets('album cards say how many photos they hold', (t) async {
    final server = _library(3);
    final trip = server.addAlbum('Trip')['id'] as String;
    final one = server.addAlbum('One')['id'] as String;
    server
      ..addAlbum('Empty')
      ..addToAlbum(trip, 'a0')
      ..addToAlbum(trip, 'a1')
      ..addToAlbum(one, 'a2');
    final c = await pumpSignedInApp(t, server);
    c.read(routerProvider).go(Routes.albums);
    await t.pumpAndSettle();
    expect(find.text('2 photos'), findsOneWidget);
    expect(find.text('1 photo'), findsOneWidget);
    expect(find.text('Empty'), findsOneWidget);
    expect(find.text('No photos'), findsOneWidget);
  });

  group('tile size', () {
    double width(WidgetTester t, String id) => t.getSize(_tile(id)).width;

    testWidgets('small tiles are remembered', (t) async {
      await pumpSignedInApp(t, _library(8));
      final normal = width(t, 'a0');
      await t.tap(find.byTooltip('Smaller photos'));
      await t.pumpAndSettle();
      expect(width(t, 'a0'), lessThan(normal));

      await t.pumpWidget(const SizedBox());
      await pumpSignedInApp(t, _library(8));
      expect(width(t, 'a0'), lessThan(normal));
      expect(find.byTooltip('Larger photos'), findsOneWidget);
    });

    testWidgets('changing it, or the window, keeps the place', (t) async {
      await pumpSignedInApp(t, _library(190));
      final position = t
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      while (_tile('a120').evaluate().isEmpty) {
        position.jumpTo(position.pixels + 200);
        await t.pump();
      }
      await t.tap(find.byTooltip('Smaller photos'));
      await t.pumpAndSettle();
      expect(_tile('a120'), findsOneWidget);

      t.view.physicalSize = const Size(1360, 800);
      await t.pumpAndSettle();
      expect(_tile('a120'), findsOneWidget);
    });
  });
}
