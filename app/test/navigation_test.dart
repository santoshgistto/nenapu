import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/app.dart';
import 'package:nenapu/src/library/asset_picture.dart';
import 'package:nenapu/src/library/timeline_controller.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu/src/viewer/viewer_screen.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import 'editing/pictures.dart';
import 'fake_server.dart';
import 'signed_in.dart';

/// Moving around the app: nothing blank on the way, and nobody loses
/// their place.

/// Photos six hours apart, newest first: four to a day.
FakeServer _library(int count) => FakeServer()
  ..fileBytes = jpeg(30, 30)
  ..assets.addAll([
    for (var i = 0; i < count; i++)
      FakeServer.assetJson(
        'a$i',
        takenAt: DateTime.utc(
          2026,
          12,
          20,
          12,
        ).subtract(Duration(hours: 6 * i)).toIso8601String(),
      ),
  ]);

bool _isLargePicture(http.Request r) =>
    r.url.path.startsWith('/api/files/assets/') &&
    !r.url.queryParameters.containsKey('thumb');

String _address(ProviderContainer c) =>
    c.read(routerProvider).routeInformationProvider.value.uri.path;

Finder _tab(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

ScrollPosition _timelinePosition(WidgetTester t) => t
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

/// Pumps the app without waiting for it to go quiet: with more photos to
/// load, a progress circle keeps turning.
Future<ProviderContainer> _pumpLong(WidgetTester t, FakeServer server) async {
  t.view
    ..physicalSize = const Size(400, 800)
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final container = signedInContainer(server);
  await t.pumpWidget(
    UncontrolledProviderScope(container: container, child: const NenapuApp()),
  );
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  return container;
}

/// Lets answers arrive when nothing on screen is moving to wait for.
Future<void> _answers(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 10));
  }
  await t.pumpAndSettle();
}

void main() {
  // Pictures loaded by one test must not spare the next one a request.
  setUp(
    () => PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages(),
  );

  group('back', () {
    late int closed;

    setUp(() {
      closed = 0;
      TestWidgetsFlutterBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'SystemNavigator.pop') closed++;
            return null;
          });
    });

    tearDown(() {
      TestWidgetsFlutterBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    for (final tab in ['Albums', 'Favorites']) {
      testWidgets('from $tab goes to Photos', (t) async {
        final c = await pumpSignedInApp(t, FakeServer());
        await t.tap(_tab(tab));
        await t.pumpAndSettle();

        await t.binding.handlePopRoute();
        await t.pumpAndSettle();

        expect(_address(c), Routes.timeline);
        expect(closed, 0);
      });
    }

    testWidgets('from Photos closes the app', (t) async {
      await pumpSignedInApp(t, FakeServer());
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(closed, 1);
    });

    testWidgets('from inside an album goes to the albums', (t) async {
      final server = FakeServer()..addAlbum('Trip');
      final c = await pumpSignedInApp(t, server);
      await t.tap(_tab('Albums'));
      await t.pumpAndSettle();
      await t.tap(find.text('Trip'));
      await t.pumpAndSettle();

      await t.binding.handlePopRoute();
      await t.pumpAndSettle();

      expect(_address(c), Routes.albums);
      expect(closed, 0);
    });
  });

  group('addresses', () {
    testWidgets('an open photo has its own', (t) async {
      final c = await pumpSignedInApp(t, _library(1));
      await t.tap(find.byKey(const ValueKey('tile-a0')));
      await t.pumpAndSettle();
      expect(_address(c), Routes.asset('a0'));
    });

    testWidgets('an open album has its own', (t) async {
      final server = FakeServer()..addAlbum('Trip');
      final c = await pumpSignedInApp(t, server);
      await t.tap(_tab('Albums'));
      await t.pumpAndSettle();
      await t.tap(find.text('Trip'));
      await t.pumpAndSettle();
      expect(_address(c), Routes.album(server.albums.single['id'] as String));
    });
  });

  group('timeline', () {
    Future<void> scrolledTo(WidgetTester t, String id) async {
      final position = _timelinePosition(t);
      while (find.byKey(ValueKey('tile-$id')).evaluate().isEmpty) {
        position.jumpTo(position.pixels + 300);
        await t.pump();
      }
    }

    testWidgets('a refresh keeps every photo that was loaded', (t) async {
      final c = await _pumpLong(t, _library(700));
      final timeline = c.read(timelineControllerProvider.notifier);
      await timeline.loadMore();
      await timeline.loadMore();

      await timeline.refresh();
      expect(
        c.read(timelineControllerProvider).requireValue.assets,
        hasLength(600),
      );

      await timeline.loadMore();
      final state = c.read(timelineControllerProvider).requireValue;
      expect(state.assets, hasLength(700));
      expect({for (final a in state.assets) a.id}, hasLength(700));
      expect(state.hasMore, isFalse);
    });

    testWidgets('new photos do not move the ones on screen', (t) async {
      final server = _library(190);
      final c = await _pumpLong(t, server);
      await scrolledTo(t, 'a120');
      await t.pump();
      final tile = find.byKey(const ValueKey('tile-a120'));
      final before = t.getTopLeft(tile);

      server.assets.insertAll(0, [
        for (var i = 0; i < 7; i++)
          FakeServer.assetJson('new$i', takenAt: '2026-12-22 1$i:00:00.000Z'),
      ]);
      await c.read(timelineControllerProvider.notifier).refresh();
      await t.pump();
      await t.pump();

      expect(t.getTopLeft(tile).dx, before.dx);
      expect(t.getTopLeft(tile).dy, moreOrLessEquals(before.dy));
    });

    testWidgets('new photos show at once when already at the top', (t) async {
      final server = _library(30);
      final c = await _pumpLong(t, server);
      server.assets.insert(
        0,
        FakeServer.assetJson('new', takenAt: '2026-12-22 10:00:00.000Z'),
      );
      await c.read(timelineControllerProvider.notifier).refresh();
      await t.pump();
      await t.pump();
      expect(_timelinePosition(t).pixels, 0);
      expect(find.byKey(const ValueKey('tile-new')), findsOneWidget);
    });

    testWidgets('a refresh that fails keeps the photos and says so', (t) async {
      final server = _library(3);
      await pumpSignedInApp(t, server);
      server.reachable = false;

      await t.fling(find.byType(CustomScrollView), const Offset(0, 400), 1000);
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('tile-a0')), findsOneWidget);
      expect(find.text("Couldn't refresh your photos."), findsOneWidget);
    });

    testWidgets('tapping Photos again scrolls to the top', (t) async {
      await _pumpLong(t, _library(190));
      await scrolledTo(t, 'a120');

      await t.tap(_tab('Photos'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));

      expect(_timelinePosition(t).pixels, 0);
    });

    testWidgets('a tile responds to being pressed', (t) async {
      await pumpSignedInApp(t, _library(1));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('tile-a0')),
          matching: find.byType(InkWell),
        ),
        findsOneWidget,
      );
    });
  });

  group('viewer', () {
    Finder picture(String id, AssetImageSize size) => find.byWidgetPredicate(
      (w) => w is AssetPicture && w.asset.id == id && w.size == size,
    );

    testWidgets('shows the small picture while the large one loads', (t) async {
      final server = _library(2);
      await pumpSignedInApp(t, server);
      server.hold = _isLargePicture;

      await t.tap(find.byKey(const ValueKey('tile-a0')));
      await t.pumpAndSettle();

      final viewer = find.byType(ViewerScreen);
      final small = find.descendant(
        of: viewer,
        matching: picture('a0', AssetImageSize.thumb),
      );
      expect(small, findsOneWidget);
      // Where the middle square of a 4:3 photo will be.
      final screen = t.getSize(viewer);
      final height = screen.width * 3 / 4 < screen.height
          ? screen.width * 3 / 4
          : screen.height;
      expect(t.getSize(small).height, moreOrLessEquals(height, epsilon: 1));
      expect(t.getSize(small).width, moreOrLessEquals(height, epsilon: 1));

      // Nothing on the way may paint the light grey of a loading tile.
      final grey = Theme.of(t.element(viewer))
          .colorScheme
          .surfaceContainerHighest;
      expect(
        find.descendant(
          of: viewer,
          matching: find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color == grey,
          ),
        ),
        findsNothing,
      );
      server.release();
      await t.pumpAndSettle();
    });

    testWidgets('fetches the photos on either side ahead', (t) async {
      final server = _library(5)..now = DateTime.now();
      await pumpSignedInApp(t, server);
      await t.runAsync(() async {
        await t.tap(find.byKey(const ValueKey('tile-a2')));
        for (var i = 0; i < 20; i++) {
          await t.pump(const Duration(milliseconds: 50));
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      final large = {
        for (final r in server.requests.where(_isLargePicture))
          r.url.pathSegments[3],
      };
      expect(large, {'a1', 'a2', 'a3'});
    });

    testWidgets('from an album, swipes through that album only', (t) async {
      final server = _library(4);
      final id = server.addAlbum('Trip')['id'] as String;
      server
        ..addToAlbum(id, 'a0')
        ..addToAlbum(id, 'a3');
      final c = await pumpSignedInApp(t, server);
      c.read(routerProvider).go(Routes.album(id));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('album-tile-a0')));
      await t.pumpAndSettle();

      await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('viewer-page-a3')), findsOneWidget);
    });
  });

  group('album', () {
    late FakeServer server;
    late String id;

    setUp(() {
      server = _library(3);
      id = server.addAlbum('Trip')['id'] as String;
      server.addToAlbum(id, 'a0');
    });

    bool aboutThisAlbum(http.Request r) =>
        (r.url.path.contains('album_assets') &&
            // Not the count on the album's card.
            r.url.queryParameters['perPage'] != '1') ||
        r.url.path.endsWith('/$id');

    Future<void> openAlbum(WidgetTester t) async {
      await t.tap(find.text('Trip'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
    }

    testWidgets('opens with its name before the server answers', (t) async {
      await pumpSignedInApp(t, server);
      await t.tap(_tab('Albums'));
      await t.pumpAndSettle();
      server.hold = aboutThisAlbum;
      await openAlbum(t);

      expect(find.widgetWithText(AppBar, 'Trip'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(NapiLoading), findsNothing);
      expect(find.bySemanticsLabel('Loading photos'), findsOneWidget);
      // Both questions are asked at once.
      expect(server.requests.where(aboutThisAlbum), hasLength(2));

      server.release();
      await _answers(t);
      expect(find.byKey(const ValueKey('album-tile-a0')), findsOneWidget);
    });

    testWidgets('opened again, shows what it had and then updates', (t) async {
      await pumpSignedInApp(t, server);
      await t.tap(_tab('Albums'));
      await t.pumpAndSettle();
      await openAlbum(t);
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();

      server
        ..addToAlbum(id, 'a1')
        ..hold = aboutThisAlbum;
      await openAlbum(t);
      expect(find.byKey(const ValueKey('album-tile-a0')), findsOneWidget);
      expect(find.byKey(const ValueKey('album-tile-a1')), findsNothing);

      server.release();
      await _answers(t);
      expect(find.byKey(const ValueKey('album-tile-a1')), findsOneWidget);
    });

    testWidgets('a photo deleted in the viewer leaves the album', (t) async {
      final c = await pumpSignedInApp(t, server);
      c.read(routerProvider).go(Routes.album(id));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('album-tile-a0')));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Delete'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Delete'));
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('album-tile-a0')), findsNothing);
      expect(find.text('This album is empty'), findsOneWidget);
    });

    testWidgets('opened again with the server away, keeps what it had', (
      t,
    ) async {
      await pumpSignedInApp(t, server);
      await t.tap(_tab('Albums'));
      await t.pumpAndSettle();
      await openAlbum(t);
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();

      server.reachable = false;
      await openAlbum(t);
      await _answers(t);

      expect(find.byKey(const ValueKey('album-tile-a0')), findsOneWidget);
      expect(find.text("Couldn't refresh this album."), findsOneWidget);
    });
  });
}
