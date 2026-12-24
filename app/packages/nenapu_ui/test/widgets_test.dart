import 'dart:ui' show SemanticsFlag;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

Future<void> _pump(
  WidgetTester t,
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) async {
  t.view
    ..physicalSize = const Size(390, 700)
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: nenapuTheme(brightness),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: app!,
      ),
      home: Scaffold(body: child),
    ),
  );
}

Widget _tile(Widget tile) =>
    Center(child: SizedBox.square(dimension: 120, child: tile));

void main() {
  const picture = ColoredBox(color: Colors.white);

  for (final brightness in Brightness.values) {
    testWidgets('everything holds at 200% text size, ${brightness.name}', (
      t,
    ) async {
      await _pump(
        t,
        brightness: brightness,
        textScale: 2,
        MessagePage(
          message: Message(
            icon: Icons.cloud_off_outlined,
            title: "Couldn't load your photos",
            body: 'Check your connection and that your server is on. ' * 6,
            action: FilledButton(
              onPressed: () {},
              child: const Text('Try again'),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull);

      await _pump(
        t,
        brightness: brightness,
        textScale: 2,
        ListView(
          children: [
            const SectionHeading('Wednesday, 23 September 2026'),
            StatusCard(
              problem: true,
              children: [
                StatusLine(
                  icon: Icons.warning_amber,
                  text: 'The file is no longer on this phone. ' * 3,
                ),
              ],
            ),
            _tile(
              const PhotoTile(
                picture: picture,
                videoLength: '1:02:03',
                favorite: true,
                chosen: true,
              ),
            ),
            _tile(const PhotoTile(picture: picture, note: 'In album')),
          ],
        ),
      );
      expect(t.takeException(), isNull);
    });
  }

  group('message', () {
    testWidgets('a long one scrolls to its button', (t) async {
      var pressed = 0;
      await _pump(
        t,
        MessagePage(
          message: Message(
            title: 'Title',
            body: 'A long line of explanation. ' * 80,
            action: FilledButton(
              onPressed: () => pressed++,
              child: const Text('Go on'),
            ),
          ),
        ),
      );
      await t.scrollUntilVisible(find.text('Go on'), 200);
      await t.tap(find.text('Go on'));
      expect(pressed, 1);
    });

    testWidgets('leaves out what it is not given', (t) async {
      await _pump(t, const MessagePage(message: Message(title: 'No matches.')));
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(Text), findsOneWidget);
    });
  });

  group('tile', () {
    testWidgets('taps and long presses reach through the picture', (t) async {
      final seen = <String>[];
      await _pump(
        t,
        _tile(
          PhotoTile(
            picture: picture,
            onTap: () => seen.add('tap'),
            onLongPress: () => seen.add('long'),
          ),
        ),
      );
      await t.tap(find.byType(PhotoTile));
      await t.longPress(find.byType(PhotoTile));
      expect(seen, ['tap', 'long']);
    });

    testWidgets('says what it is to a screen reader', (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, _tile(PhotoTile(picture: picture, onTap: () {})));
      expect(
        t.getSemantics(find.byType(PhotoTile)),
        isSemantics(label: 'Photo', isButton: true, hasTapAction: true),
      );

      await _pump(
        t,
        _tile(
          PhotoTile(
            picture: picture,
            videoLength: '1:15',
            favorite: true,
            chosen: true,
            onTap: () {},
          ),
        ),
      );
      expect(
        t.getSemantics(find.byType(PhotoTile)),
        isSemantics(
          label: 'Video, 1:15, favorite',
          isButton: true,
          isSelected: true,
        ),
      );

      await _pump(
        t,
        _tile(const PhotoTile(picture: picture, note: 'In album')),
      );
      expect(
        t.getSemantics(find.byType(PhotoTile)),
        isSemantics(label: 'Photo, In album'),
      );
      handle.dispose();
    });

    testWidgets('shows a tick only when chosen', (t) async {
      await _pump(t, _tile(const PhotoTile(picture: picture)));
      expect(find.byIcon(Icons.check), findsNothing);
      await _pump(t, _tile(const PhotoTile(picture: picture, chosen: false)));
      expect(find.byIcon(Icons.check), findsNothing);
      await _pump(t, _tile(const PhotoTile(picture: picture, chosen: true)));
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    testWidgets('keeps its shape while there is no picture', (t) async {
      await _pump(
        t,
        _tile(const PhotoTile(picture: SizedBox.shrink(), videoLength: '0:10')),
      );
      expect(t.getSize(find.byType(PhotoTile)), const Size(120, 120));
      expect(find.text('0:10'), findsOneWidget);
    });
  });

  testWidgets('the prints fit a narrow phone and say nothing', (t) async {
    final handle = t.ensureSemantics();
    await _pump(t, const Center(child: SizedBox(width: 272, child: Prints())));
    expect(t.takeException(), isNull);
    expect(find.byType(Image), findsNWidgets(3));
    expect(find.semantics.byFlag(SemanticsFlag.isImage), findsNothing);
    for (final e in find.byType(Image).evaluate()) {
      final box = e.renderObject! as RenderBox;
      final left = box.localToGlobal(Offset.zero).dx;
      expect(left, greaterThan(0));
    }
    handle.dispose();
  });

  group('confirm', () {
    Future<bool?> ask(WidgetTester t, Future<void> Function() answer) async {
      bool? result;
      await _pump(
        t,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await askToConfirm(
              context,
              title: 'Sure?',
              message: 'Delete this album?',
              confirm: 'Delete',
            ),
            child: const Text('open'),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.text('Sure?'), findsOneWidget);
      expect(find.text('Delete this album?'), findsOneWidget);
      await answer();
      await t.pumpAndSettle();
      return result;
    }

    testWidgets('yes', (t) async {
      expect(await ask(t, () => t.tap(find.text('Delete'))), isTrue);
    });
    testWidgets('cancel', (t) async {
      expect(await ask(t, () => t.tap(find.text('Cancel'))), isFalse);
    });
    testWidgets('tapping outside is no', (t) async {
      expect(await ask(t, () => t.tapAt(const Offset(5, 5))), isFalse);
    });
  });

  testWidgets('a field holds its label and shows when it is in use', (t) async {
    final text = TextEditingController(text: 'photos.example.com');
    addTearDown(text.dispose);
    await _pump(
      t,
      Center(
        child: TextField(
          controller: text,
          decoration: const InputDecoration(labelText: 'Server address'),
        ),
      ),
    );
    final field = find.byType(InputDecorator);
    expect(
      t.getTopLeft(find.text('Server address')).dy,
      greaterThan(t.getTopLeft(field).dy + 2),
    );

    // Material's own filled field: its line turns green.
    await t.tap(find.byType(TextField));
    await t.pumpAndSettle();
    final colors = nenapuTheme(Brightness.light).colorScheme;
    final decoration = t.widget<InputDecorator>(field).decoration;
    expect(decoration.filled, isTrue);
    expect(
      find.byType(TextField),
      paints..line(color: colors.primary, strokeWidth: 2),
    );
  });

  testWidgets('a new notice takes the place of the last', (t) async {
    late BuildContext inside;
    await _pump(
      t,
      Builder(
        builder: (context) {
          inside = context;
          return const SizedBox();
        },
      ),
    );
    showNotice(inside, 'one');
    await t.pumpAndSettle();
    showNotice(inside, 'two');
    await t.pumpAndSettle();
    expect(find.text('one'), findsNothing);
    expect(find.text('two'), findsOneWidget);
  });

  testWidgets('a problem card stands out from a normal one', (t) async {
    await _pump(
      t,
      ListView(
        children: const [
          StatusCard(children: [Text('fine')]),
          StatusCard(problem: true, children: [Text('bad')]),
        ],
      ),
    );
    final colors = nenapuTheme(Brightness.light).colorScheme;
    Color? behind(String text) => t
        .widget<Material>(
          find
              .ancestor(of: find.text(text), matching: find.byType(Material))
              .first,
        )
        .color;
    expect(behind('fine'), colors.surfaceContainerHighest);
    expect(behind('bad'), colors.errorContainer);
    expect(
      DefaultTextStyle.of(t.element(find.text('bad'))).style.color,
      colors.onErrorContainer,
    );
  });
}
