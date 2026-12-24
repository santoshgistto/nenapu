import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

void main() {
  Future<void> pump(WidgetTester t, Widget child, {double scale = 1}) =>
      t.pumpWidget(
        MaterialApp(
          theme: nenapuTheme(Brightness.light),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: app!,
          ),
          home: Scaffold(body: Center(child: child)),
        ),
      );

  test('columns follow the window width', () {
    int normal(double w) => photoColumns(w, small: false);
    int small(double w) => photoColumns(w, small: true);
    expect([normal(320), normal(599)], [3, 3]);
    expect([small(320), small(599)], [4, 4]);
    expect([normal(600), normal(839)], [4, 4]);
    expect([small(600), small(839)], [6, 6]);
    expect([normal(840), normal(1199)], [6, 6]);
    expect([small(840), small(1199)], [8, 8]);
    expect([normal(1200), normal(1360)], [6, 6]);
    expect([small(1200), small(1360)], [8, 8]);
    for (var w = 1200.0; w < 5200; w += 37) {
      final room = w - 274;
      expect(room / normal(w), lessThanOrEqualTo(190), reason: '$w');
      expect(small(w), greaterThan(normal(w)), reason: '$w');
    }
  });

  group('choosing', () {
    testWidgets('a mouse over a tile offers a tick', (t) async {
      var chosen = 0;
      var opened = 0;
      await pump(
        t,
        SizedBox.square(
          dimension: 150,
          child: PhotoTile(
            picture: const ColoredBox(color: Colors.white),
            onTap: () => opened++,
            onChoose: () => chosen++,
          ),
        ),
      );
      expect(find.byTooltip('Select'), findsNothing);

      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(t.getCenter(find.byType(PhotoTile)));
      await t.pump();
      await t.tap(find.byTooltip('Select'));
      expect((chosen, opened), (1, 0));

      await mouse.moveTo(Offset.zero);
      await t.pump();
      expect(find.byTooltip('Select'), findsNothing);
    });

    testWidgets('while choosing, every tile shows whether it is', (t) async {
      for (final chosen in [true, false]) {
        await pump(
          t,
          SizedBox.square(
            dimension: 150,
            child: PhotoTile(
              picture: const ColoredBox(color: Colors.white),
              chosen: chosen,
              onTap: () {},
            ),
          ),
        );
        expect(
          find.byIcon(Icons.check),
          chosen ? findsOneWidget : findsNothing,
        );
        expect(
          find.byKey(const ValueKey('not chosen')),
          chosen ? findsNothing : findsOneWidget,
        );
      }
    });
  });

  group('album card', () {
    testWidgets('names the album and opens it', (t) async {
      final handle = t.ensureSemantics();
      var opened = 0;
      await pump(
        t,
        SizedBox.square(
          dimension: 170,
          child: AlbumCard(
            name: 'Trip',
            detail: '12 photos',
            onTap: () => opened++,
          ),
        ),
      );
      expect(find.byIcon(Icons.photo_album_outlined), findsOneWidget);
      expect(
        t.getSemantics(find.byType(AlbumCard)),
        isSemantics(label: 'Trip, 12 photos', isButton: true),
      );
      await t.tap(find.byType(AlbumCard));
      expect(opened, 1);
      handle.dispose();
    });

    testWidgets('a long name holds at 200% text size', (t) async {
      await pump(
        t,
        scale: 2,
        SizedBox.square(
          dimension: 170,
          child: AlbumCard(
            name: 'A very long album name that goes on and on and on',
            detail: '1,204 photos',
            picture: const ColoredBox(color: Colors.white),
            onTap: () {},
          ),
        ),
      );
      expect(t.takeException(), isNull);
      expect(find.byIcon(Icons.photo_album_outlined), findsNothing);
    });
  });

  testWidgets('a heading can carry the date beside it', (t) async {
    await pump(t, const SectionHeading('Today', detail: '24 December 2026'));
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('24 December 2026'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
