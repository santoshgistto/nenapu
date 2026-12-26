import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/app.dart';
import 'package:nenapu/src/auth/auth_controller.dart';
import 'package:nenapu/src/favorites/favorites_controller.dart';
import 'package:nenapu/src/library/timeline_controller.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu/src/trash/trash.dart';
import 'package:nenapu/src/viewer/viewer_screen.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_server.dart';
import '../people/fake_people.dart';
import '../signed_in.dart';

/// Photos a0, a1, … from newest to oldest, six hours apart.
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

List<String> _shown(WidgetTester t) => [
  for (final element in find.byType(PhotoTile).evaluate())
    (element.widget.key! as ValueKey<String>).value.substring(5),
];

Future<void> _tap(WidgetTester t, Finder what) async {
  await t.tap(what);
  await t.pumpAndSettle();
}

Future<void> _tick(WidgetTester t, List<String> ids) async {
  await t.longPress(_tile(ids.first));
  await t.pumpAndSettle();
  for (final id in ids.skip(1)) {
    await _tap(t, _tile(id));
  }
}

List<String> _timeline(ProviderContainer c) => [
  for (final a in c.read(timelineControllerProvider).requireValue.assets) a.id,
];

String _path(ProviderContainer c) => c.read(routerProvider).state.uri.path;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('one, from the viewer: no question, and Undo', (t) async {
    final server = _library(4);
    final c = await pumpSignedInApp(t, server);
    await _tap(t, _tile('a1'));
    await _tap(t, find.byTooltip('Delete'));

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(ViewerScreen), findsNothing);
    expect(find.text('Moved to trash'), findsOneWidget);
    expect(_shown(t), ['a0', 'a2', 'a3']);
    expect(server.trash.single['id'], 'a1');

    await _tap(t, find.text('Undo'));
    expect(find.text('Restored'), findsOneWidget);
    expect(_shown(t), ['a0', 'a1', 'a2', 'a3']);
    expect(server.trash, isEmpty);
    expect(_path(c), Routes.timeline);
  });

  testWidgets('two quick taps delete one photo', (t) async {
    final server = _library(4);
    await pumpSignedInApp(t, server);
    await _tap(t, _tile('a1'));
    await t.tap(find.byTooltip('Delete'));
    await t.tap(find.byTooltip('Delete'));
    await t.pumpAndSettle();
    expect(server.trash, hasLength(1));
    expect(find.text('Moved to trash'), findsOneWidget);
  });

  testWidgets('Undo after a refresh, and from another section', (t) async {
    final server = _library(4);
    final c = await pumpSignedInApp(t, server);
    await _tick(t, ['a1', 'a2']);
    await _tap(t, find.byTooltip('Delete'));
    expect(find.text('2 moved to trash'), findsOneWidget);
    await c.read(timelineControllerProvider.notifier).refresh();
    await _tap(t, find.text('Albums').last);
    await _tap(t, find.text('Undo'));
    expect(_timeline(c), ['a0', 'a1', 'a2', 'a3']);
  });

  testWidgets('the notice does not stay', (t) async {
    await pumpSignedInApp(t, _library(4));
    await _tick(t, ['a1']);
    await _tap(t, find.byTooltip('Delete'));
    await t.pump(const Duration(seconds: 8));
    await t.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('a failure keeps the photos and the choice', (t) async {
    final server = _library(4)..trashFailsAfter = 0;
    await pumpSignedInApp(t, server);
    await _tick(t, ['a1', 'a2']);
    await _tap(t, find.byTooltip('Delete'));
    expect(find.text("Couldn't delete. Try again."), findsOneWidget);
    expect(find.text('2 selected'), findsOneWidget);
    expect(_shown(t), hasLength(4));

    server.trashFailsAfter = null;
    await _tap(t, find.byTooltip('Delete'));
    expect(_shown(t), ['a0', 'a3']);
  });

  testWidgets('a failed Undo can be tried again', (t) async {
    final server = _library(4)..trashFailsAfter = 1;
    await pumpSignedInApp(t, server);
    await _tick(t, ['a1']);
    await _tap(t, find.byTooltip('Delete'));
    await _tap(t, find.text('Undo'));
    expect(find.text("Couldn't restore everything."), findsOneWidget);
    server.trashFailsAfter = null;
    await _tap(t, find.text('Try again'));
    expect(_shown(t), ['a0', 'a1', 'a2', 'a3']);
  });

  testWidgets('from an album; removing from it stays its own', (t) async {
    final server = _library(4);
    final id = server.addAlbum('Trip', cover: 'a0')['id'] as String;
    for (final a in ['a0', 'a1', 'a2']) {
      server.addToAlbum(id, a);
    }
    final c = await pumpSignedInApp(t, server);
    c.read(routerProvider).go(Routes.album(id));
    await t.pumpAndSettle();
    await _tick(t, ['a0']);
    expect(find.byTooltip('Remove from album'), findsOneWidget);
    await _tap(t, find.byTooltip('Delete'));
    expect(_shown(t), ['a1', 'a2']);

    // Its cover is in the trash.
    c.read(routerProvider).go(Routes.albums);
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.photo_album_outlined), findsWidgets);
    expect(find.text('2 photos'), findsOneWidget);

    c.read(routerProvider).go(Routes.album(id));
    await t.pumpAndSettle();
    await _tap(t, find.text('Undo'));
    expect(_shown(t), ['a0', 'a1', 'a2']);
  });

  testWidgets('an album left open hears of all that was deleted', (t) async {
    final server = _library(5);
    final id = server.addAlbum('Trip')['id'] as String;
    for (final a in ['a0', 'a1', 'a2']) {
      server.addToAlbum(id, a);
    }
    final c = await pumpSignedInApp(t, server);
    c.read(routerProvider).go(Routes.album(id));
    await t.pumpAndSettle();
    c.read(routerProvider).go(Routes.timeline);
    await t.pumpAndSettle();
    for (final a in ['a0', 'a1']) {
      await _tick(t, [a]);
      await _tap(t, find.byTooltip('Delete'));
    }
    await _tap(t, find.text('Albums').last);
    expect(_shown(t), ['a2']);
  });

  testWidgets('from Favorites', (t) async {
    final server = _library(4);
    server.assets[1]['favorite'] = true;
    server.assets[2]['favorite'] = true;
    final c = await pumpSignedInApp(t, server);
    c.read(routerProvider).go(Routes.favorites);
    await t.pumpAndSettle();
    await _tick(t, ['a1']);
    await _tap(t, find.byTooltip('Delete'));
    expect(_shown(t), ['a2']);
    await _tap(t, find.text('Undo'));
    expect(_shown(t), ['a1', 'a2']);
    expect(_timeline(c), ['a0', 'a1', 'a2', 'a3']);
  });

  group('from a person', () {
    late FakeServer server;

    Future<ProviderContainer> open(WidgetTester t) async {
      server = _library(4);
      FakePeople(server).add('p1', 'Amma', ['a0', 'a1']);
      final c = await pumpSignedInApp(t, server);
      c.read(routerProvider).go(Routes.person('p1'));
      await t.pumpAndSettle();
      return c;
    }

    testWidgets('one of several', (t) async {
      await open(t);
      await _tick(t, ['a0']);
      await _tap(t, find.byTooltip('Delete'));
      expect(_shown(t), ['a1']);
      await _tap(t, find.text('Undo'));
      expect(_shown(t), ['a0', 'a1']);
    });

    testWidgets('the last ones: back to People, and Undo works', (t) async {
      final c = await open(t);
      await _tick(t, ['a0', 'a1']);
      await _tap(t, find.byTooltip('Delete'));
      expect(_path(c), Routes.people);
      expect(find.text('Amma'), findsNothing);
      await _tap(t, find.text('Undo'));
      expect(find.text('Amma'), findsOneWidget);
    });

    testWidgets('the last one, from the viewer', (t) async {
      final c = await open(t);
      await _tick(t, ['a0']);
      await _tap(t, find.byTooltip('Delete'));
      await _tap(t, _tile('a1'));
      await _tap(t, find.byTooltip('Delete'));
      expect(_path(c), Routes.people);
      expect(find.text('Undo'), findsOneWidget);
    });
  });

  test('more than the server takes at once', () async {
    final server = _library(1100);
    final c = signedInContainer(server);
    await c.read(trashProvider.future);
    await c.read(timelineControllerProvider.future);
    final timeline = c.read(timelineControllerProvider.notifier);
    while (c.read(timelineControllerProvider).requireValue.hasMore) {
      await timeline.loadMore();
    }
    final all = c.read(timelineControllerProvider).requireValue.assets;
    final trash = c.read(trashProvider.notifier);
    server.trashFailsAfter = 2;
    final moved = await trash.move(all);
    expect(moved!.count, 1000);
    expect(_timeline(c), hasLength(100));
    server.trashFailsAfter = null;
    expect(await moved.undo(), isTrue);
    expect(_timeline(c), [for (var i = 0; i < 1100; i++) 'a$i']);
  });

  test('nothing is skipped when loading on after deleting', () async {
    final server = _library(450);
    final c = signedInContainer(server);
    await c.read(trashProvider.future);
    await c.read(timelineControllerProvider.future);
    final timeline = c.read(timelineControllerProvider.notifier);
    expect(_timeline(c).length, lessThan(450));
    final first = c
        .read(timelineControllerProvider)
        .requireValue
        .assets
        .take(50)
        .toList();
    await c.read(trashProvider.notifier).move(first);
    while (c.read(timelineControllerProvider).requireValue.hasMore) {
      await timeline.loadMore();
    }
    expect(_timeline(c), [for (var i = 50; i < 450; i++) 'a$i']);
  });

  testWidgets('a page that was asked for before does not bring it back', (
    t,
  ) async {
    final server = _library(4);
    final c = await pumpSignedInApp(t, server);
    final a1 = c.read(timelineControllerProvider).requireValue.assets[1];
    // The answer is made up before the photo is deleted, and arrives after.
    final old = [...server.assets];
    server.hold = (r) => r.url.path.endsWith('/assets/records');
    final refreshed = c.read(timelineControllerProvider.notifier).refresh();
    await t.pump();
    await c.read(trashProvider.notifier).move([a1]);
    server.assets
      ..clear()
      ..addAll(old);
    server.release();
    await refreshed;
    expect(_timeline(c), ['a0', 'a2', 'a3']);
  });

  testWidgets('one just restored is not lost to an older answer', (t) async {
    final server = _library(4);
    final c = await pumpSignedInApp(t, server);
    final a1 = c.read(timelineControllerProvider).requireValue.assets[1];
    final moved = await c.read(trashProvider.notifier).move([a1]);
    expect(await moved!.undo(), isTrue);
    await c.read(timelineControllerProvider.notifier).refresh();
    expect(_timeline(c), ['a0', 'a1', 'a2', 'a3']);
  });

  testWidgets('all that was loaded: the rest follows', (t) async {
    final server = _library(450);
    final c = signedInContainer(server);
    await t.pumpWidget(
      UncontrolledProviderScope(container: c, child: const NenapuApp()),
    );
    Future<void> wait() async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await wait();
    final loaded = c.read(timelineControllerProvider).requireValue.assets;
    expect(loaded, hasLength(200));
    server.hold = (r) => r.url.path.endsWith('/assets/records');
    await c.read(trashProvider.notifier).move(loaded);
    await wait();
    expect(find.text('No photos yet'), findsNothing);
    server.release();
    await wait();
    expect(_shown(t).first, 'a200');
    expect(find.text('No photos yet'), findsNothing);
  });

  testWidgets('Undo says nothing to somebody else', (t) async {
    final server = _library(4);
    final c = await pumpSignedInApp(t, server);
    final a1 = c.read(timelineControllerProvider).requireValue.assets[1];
    final moved = await c.read(trashProvider.notifier).move([a1]);
    (c.read(authControllerProvider.notifier) as SignedInAuth).switchAccount();
    await t.pumpAndSettle();
    expect(await moved!.undo(), isNull);
    expect(server.trash, hasLength(1));
  });

  testWidgets('Favorites do not take a deleted photo from an old answer', (
    t,
  ) async {
    final server = _library(4);
    for (final a in server.assets) {
      a['favorite'] = true;
    }
    final c = await pumpSignedInApp(t, server);
    final before = await c.read(favoritesControllerProvider.future);
    final old = [...server.assets];
    server.hold = (r) => '${r.url}'.contains('favorite');
    final refreshed = c.read(favoritesControllerProvider.notifier).refresh();
    await t.pump();
    await c.read(trashProvider.notifier).move([before[1]]);
    server.assets
      ..clear()
      ..addAll(old);
    server.release();
    await refreshed;
    expect(c.read(favoritesControllerProvider).requireValue.map((a) => a.id), [
      'a0',
      'a2',
      'a3',
    ]);
  });

  group('without a trash', () {
    testWidgets('it asks, and says that it is for good', (t) async {
      final server = _library(3)..knowsTrash = false;
      await pumpSignedInApp(t, server);
      await _tap(t, _tile('a1'));
      await _tap(t, find.byTooltip('Delete'));
      expect(find.textContaining('This cannot be undone.'), findsOneWidget);
      await _tap(t, find.widgetWithText(FilledButton, 'Delete'));
      expect(_shown(t), ['a0', 'a2']);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('it asks while that is not known', (t) async {
      final server = _library(3)
        ..hold = (r) => r.url.path == '/api/nenapu/trash';
      await pumpSignedInApp(t, server);
      await _tap(t, _tile('a1'));
      await _tap(t, find.byTooltip('Delete'));
      expect(find.textContaining('This cannot be undone.'), findsOneWidget);
      server.release();
      await t.pumpAndSettle();
    });
  });
}
