import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/router.dart';

import '../fake_server.dart';
import '../signed_in.dart';

Future<void> _openAlbums(WidgetTester t, FakeServer server) async {
  final container = await pumpSignedInApp(t, server);
  container.read(routerProvider).go(Routes.albums);
  await t.pumpAndSettle();
}

Future<void> _openAlbum(WidgetTester t, FakeServer server, String id) async {
  final container = await pumpSignedInApp(t, server);
  container.read(routerProvider).go(Routes.album(id));
  await t.pumpAndSettle();
}

void main() {
  group('albums screen', () {
    testWidgets('empty state', (t) async {
      await _openAlbums(t, FakeServer());
      expect(find.text('No albums yet'), findsOneWidget);
    });

    testWidgets('lists albums by name', (t) async {
      final server = FakeServer();
      server
        ..addAlbum('Goa 2026')
        ..addAlbum('Family');
      await _openAlbums(t, server);

      expect(find.text('Goa 2026'), findsOneWidget);
      expect(find.text('Family'), findsOneWidget);
    });

    testWidgets('create an album', (t) async {
      final server = FakeServer();
      await _openAlbums(t, server);

      await t.tap(find.text('New album'));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'Album name'),
        'Goa 2026',
      );
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'Create'));
      await t.pumpAndSettle();

      expect(server.albums.single['name'], 'Goa 2026');
      expect(find.text('Goa 2026'), findsOneWidget);
      expect(find.text('No albums yet'), findsNothing);
    });

    testWidgets('an empty name cannot be created', (t) async {
      final server = FakeServer();
      await _openAlbums(t, server);

      await t.tap(find.text('New album'));
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField, 'Album name'), '   ');
      await t.pump();

      final create = t.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Create'),
      );
      expect(create.onPressed, isNull);
    });

    testWidgets('rename an album', (t) async {
      final server = FakeServer()..addAlbum('Trip');
      await _openAlbums(t, server);

      await t.tap(find.byTooltip('Album options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Rename'));
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField, 'Album name'), 'Goa');
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'Rename'));
      await t.pumpAndSettle();

      expect(server.albums.single['name'], 'Goa');
      expect(find.text('Goa'), findsOneWidget);
      expect(find.text('Trip'), findsNothing);
    });

    testWidgets('delete an album after confirming', (t) async {
      final server = FakeServer()..addAlbum('Trip');
      await _openAlbums(t, server);

      await t.tap(find.byTooltip('Album options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      expect(
        find.text('Delete this album? Its photos stay in your library.'),
        findsOneWidget,
      );
      await t.tap(find.widgetWithText(FilledButton, 'Delete'));
      await t.pumpAndSettle();

      expect(server.albums, isEmpty);
      expect(find.text('No albums yet'), findsOneWidget);
    });

    testWidgets('a load error offers to try again', (t) async {
      final server = FakeServer(reachable: false);
      await _openAlbums(t, server);
      expect(find.text("Couldn't load your albums"), findsOneWidget);

      server
        ..reachable = true
        ..addAlbum('Trip');
      await t.tap(find.widgetWithText(FilledButton, 'Try again'));
      await t.pumpAndSettle();
      expect(find.text('Trip'), findsOneWidget);
    });

    testWidgets('tapping an album opens it', (t) async {
      final server = FakeServer()..addAlbum('Trip');
      final container = await pumpSignedInApp(t, server);
      container.read(routerProvider).go(Routes.albums);
      await t.pumpAndSettle();

      await t.tap(find.text('Trip'));
      await t.pumpAndSettle();

      expect(
        container.read(routerProvider).state.uri.path,
        Routes.album(server.albums.single['id'] as String),
      );
    });
  });

  group('album screen', () {
    FakeServer withAlbum() {
      final server = FakeServer()
        ..assets.addAll([
          FakeServer.assetJson('a1'),
          FakeServer.assetJson('a2'),
          FakeServer.assetJson('a3'),
        ]);
      final id = server.addAlbum('Trip')['id'] as String;
      server.addToAlbum(id, 'a1');
      return server;
    }

    testWidgets('shows the name and the photos in it', (t) async {
      final server = withAlbum();
      await _openAlbum(t, server, server.albums.single['id'] as String);

      expect(find.text('Trip'), findsOneWidget);
      expect(find.byKey(const ValueKey('album-tile-a1')), findsOneWidget);
      expect(find.byKey(const ValueKey('album-tile-a2')), findsNothing);
    });

    testWidgets('an empty album offers to add photos', (t) async {
      final server = FakeServer();
      final id = server.addAlbum('Empty')['id'] as String;
      await _openAlbum(t, server, id);

      expect(find.text('This album is empty'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Add photos'), findsOneWidget);
    });

    testWidgets('add photos with the picker', (t) async {
      final server = withAlbum();
      final id = server.albums.single['id'] as String;
      await _openAlbum(t, server, id);

      await t.tap(find.byTooltip('Add photos'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('pick-a2')));
      await t.tap(find.byKey(const ValueKey('pick-a3')));
      await t.pump();
      await t.tap(find.widgetWithText(TextButton, 'Add 2'));
      await t.pumpAndSettle();

      expect(server.albumAssets.map((l) => l['asset']).toSet(), {
        'a1',
        'a2',
        'a3',
      });
      expect(find.byKey(const ValueKey('album-tile-a2')), findsOneWidget);
      expect(find.byKey(const ValueKey('album-tile-a3')), findsOneWidget);
    });

    testWidgets('photos already in the album are marked in the picker', (
      t,
    ) async {
      final server = withAlbum();
      await _openAlbum(t, server, server.albums.single['id'] as String);

      await t.tap(find.byTooltip('Add photos'));
      await t.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pick-a1')),
          matching: find.text('In album'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('remove a photo from the album', (t) async {
      final server = withAlbum();
      await _openAlbum(t, server, server.albums.single['id'] as String);

      await t.longPress(find.byKey(const ValueKey('album-tile-a1')));
      await t.pumpAndSettle();
      await t.tap(find.text('Remove from album'));
      await t.pumpAndSettle();

      expect(server.albumAssets, isEmpty);
      expect(
        server.assets,
        hasLength(3),
        reason: 'the photo stays in the library',
      );
      expect(find.text('This album is empty'), findsOneWidget);
    });

    testWidgets('tapping a photo opens the viewer', (t) async {
      final server = withAlbum();
      final container = await pumpSignedInApp(t, server);
      container
          .read(routerProvider)
          .go(Routes.album(server.albums.single['id'] as String));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('album-tile-a1')));
      await t.pumpAndSettle();

      expect(container.read(routerProvider).state.uri.path, Routes.asset('a1'));
    });

    testWidgets('an album that no longer exists says so', (t) async {
      await _openAlbum(t, FakeServer(), 'gone');
      expect(find.text("This album isn't available any more."), findsOneWidget);
    });
  });
}
