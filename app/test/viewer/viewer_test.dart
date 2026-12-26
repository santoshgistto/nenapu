import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/library/timeline_controller.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu/src/viewer/viewer_screen.dart';

import '../fake_server.dart';
import '../signed_in.dart';

FakeServer _library() => FakeServer()
  ..assets.addAll([
    FakeServer.assetJson(
      'a1',
      takenAt: '2024-03-03 10:00:00.000Z',
      width: 4000,
      height: 3000,
    ),
    FakeServer.assetJson(
      'v2',
      kind: 'video',
      takenAt: '2024-03-02 10:00:00.000Z',
      width: 1920,
      height: 1080,
      duration: 75,
      lat: 12.9716,
      lon: 77.5946,
    ),
    FakeServer.assetJson('a3', takenAt: '2024-03-01 10:00:00.000Z'),
  ]);

final _fakeVideo = videoPlayerBuilderProvider.overrideWithValue(
  (context, url) => Text('playing ${url.path}'),
);

Future<ProviderContainer> _open(
  WidgetTester t,
  FakeServer server,
  String id,
) async {
  final container = await pumpSignedInApp(t, server, overrides: [_fakeVideo]);
  container.read(routerProvider).push(Routes.asset(id));
  await t.pumpAndSettle();
  return container;
}

String _path(ProviderContainer c) => c.read(routerProvider).state.uri.path;

void main() {
  testWidgets('opens on the tapped asset', (t) async {
    await _open(t, _library(), 'v2');
    expect(find.byKey(const ValueKey('viewer-page-v2')), findsOneWidget);
  });

  testWidgets('swipes between neighbours in timeline order', (t) async {
    await _open(t, _library(), 'v2');

    await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('viewer-page-a3')), findsOneWidget);

    await t.fling(find.byType(PageView), const Offset(300, 0), 1000);
    await t.pumpAndSettle();
    await t.fling(find.byType(PageView), const Offset(300, 0), 1000);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('viewer-page-a1')), findsOneWidget);
  });

  testWidgets('double tap zooms a photo in, and again zooms out', (t) async {
    await _open(t, _library(), 'a1');
    final viewer = find.byType(InteractiveViewer);
    double scale() => t
        .widget<InteractiveViewer>(viewer)
        .transformationController!
        .value
        .getMaxScaleOnAxis();

    expect(scale(), 1);
    await t.tap(viewer);
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(viewer);
    await t.pumpAndSettle();
    expect(scale(), greaterThan(1.5));

    await t.tap(viewer);
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(viewer);
    await t.pumpAndSettle();
    expect(scale(), 1);
  });

  testWidgets('swiping is paused while a photo is zoomed', (t) async {
    await _open(t, _library(), 'a1');
    final viewer = find.byType(InteractiveViewer);
    await t.tap(viewer);
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(viewer);
    await t.pumpAndSettle();

    await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('viewer-page-a1')), findsOneWidget);
  });

  testWidgets('a video shows a play button and plays the original', (t) async {
    await _open(t, _library(), 'v2');
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(find.textContaining('playing'), findsNothing);

    await t.tap(find.byIcon(Icons.play_arrow));
    await t.pumpAndSettle();

    expect(
      find.text('playing /api/files/assets/v2/original_v2.jpg'),
      findsOneWidget,
    );
  });

  testWidgets('a photo has no play button', (t) async {
    await _open(t, _library(), 'a1');
    expect(find.byIcon(Icons.play_arrow), findsNothing);
  });

  testWidgets('details show date, size, length and coordinates', (t) async {
    await _open(t, _library(), 'v2');
    await t.tap(find.byTooltip('Details'));
    await t.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.textContaining('2 March 2024'),
      ),
      findsOneWidget,
    );
    expect(find.text('1920 × 1080'), findsOneWidget);
    expect(find.text('1:15'), findsOneWidget);
    expect(find.text('12.97160, 77.59460'), findsOneWidget);
  });

  testWidgets('details say when the date is not the camera\'s', (t) async {
    for (final (from, note) in [
      ('', null),
      ('camera', null),
      ('name', 'Date from the file name'),
      ('file', 'Date not certain'),
      ('added', 'Date not certain'),
    ]) {
      final server = _library();
      for (final asset in server.assets) {
        asset['taken_from'] = from;
      }
      await _open(t, server, 'a1');
      await t.tap(find.byTooltip('Details'));
      await t.pumpAndSettle();
      for (final text in ['Date from the file name', 'Date not certain']) {
        expect(
          find.textContaining(text),
          text == note ? findsOneWidget : findsNothing,
          reason: from,
        );
      }
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('details leave out coordinates and length when there are none', (
    t,
  ) async {
    await _open(t, _library(), 'a1');
    await t.tap(find.byTooltip('Details'));
    await t.pumpAndSettle();

    expect(find.text('4000 × 3000'), findsOneWidget);
    expect(find.text('Location'), findsNothing);
    expect(find.text('Length'), findsNothing);
  });

  testWidgets(
    'without a trash, delete asks first; cancelling keeps the asset',
    (t) async {
      final server = _library()..knowsTrash = false;
      final container = await _open(t, server, 'a1');

      await t.tap(find.byTooltip('Delete'));
      await t.pumpAndSettle();
      expect(
        find.text(
          'Delete from Nenapu? This cannot be undone. '
          'Copies on your phone are not affected.',
        ),
        findsOneWidget,
      );

      await t.tap(find.widgetWithText(TextButton, 'Cancel'));
      await t.pumpAndSettle();
      expect(server.assets, hasLength(3));
      expect(_path(container), Routes.asset('a1'));
    },
  );

  testWidgets('confirming it removes it from the server and the timeline', (
    t,
  ) async {
    final server = _library()..knowsTrash = false;
    final container = await _open(t, server, 'a1');

    await t.tap(find.byTooltip('Delete'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();

    expect(server.assets.map((a) => a['id']), ['v2', 'a3']);
    expect(
      container
          .read(timelineControllerProvider)
          .requireValue
          .assets
          .map((a) => a.id),
      ['v2', 'a3'],
    );
    expect(_path(container), Routes.timeline);
  });

  testWidgets('failing says so and keeps the asset', (t) async {
    final server = _library()..knowsTrash = false;
    final container = await _open(t, server, 'a1');

    await t.tap(find.byTooltip('Delete'));
    await t.pumpAndSettle();
    server.reachable = false;
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();

    expect(find.text("Couldn't delete. Try again."), findsOneWidget);
    expect(
      container.read(timelineControllerProvider).requireValue.assets,
      hasLength(3),
    );
  });

  testWidgets('an asset outside the loaded timeline is fetched on its own', (
    t,
  ) async {
    final server = _library();
    final container = await pumpSignedInApp(t, server, overrides: [_fakeVideo]);
    // Present on the server, but not in what the timeline has loaded.
    server.assets.add(
      FakeServer.assetJson('old', takenAt: '2019-01-01 10:00:00.000Z'),
    );

    container.read(routerProvider).push(Routes.asset('old'));
    await t.pumpAndSettle();

    expect(find.byKey(const ValueKey('viewer-page-old')), findsOneWidget);
  });

  testWidgets('an asset that no longer exists says so', (t) async {
    await _open(t, _library(), 'gone');
    expect(find.text("This photo isn't available any more."), findsOneWidget);
  });

  testWidgets('back returns to the timeline', (t) async {
    final container = await _open(t, _library(), 'a1');
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(_path(container), Routes.timeline);
  });
}
