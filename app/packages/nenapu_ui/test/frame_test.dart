import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

const _items = [
  FrameItem(
    label: 'Photos',
    icon: Icons.photo_library_outlined,
    selectedIcon: Icons.photo_library,
  ),
  FrameItem(
    label: 'Albums',
    icon: Icons.collections_bookmark_outlined,
    selectedIcon: Icons.collections_bookmark,
  ),
];

void main() {
  Future<List<int>> pump(
    WidgetTester t,
    double width, {
    double height = 800,
    bool search = true,
    bool showHeader = true,
    double textScale = 1,
    Brightness brightness = Brightness.light,
    VoidCallback? onSearch,
  }) async {
    t.view
      ..physicalSize = Size(width, height)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final chosen = <int>[];
    await t.pumpWidget(
      MaterialApp(
        theme: nenapuTheme(brightness),
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: app!,
        ),
        home: NenapuFrame(
          items: _items,
          selected: 0,
          onSelected: chosen.add,
          logo: const Text('LOGO'),
          mark: const Text('MARK'),
          searchHint: 'Describe a photo',
          onSearch: search ? (onSearch ?? () {}) : null,
          actions: [
            IconButton(
              tooltip: 'Settings',
              onPressed: () {},
              icon: const Icon(Icons.person),
            ),
          ],
          showHeader: showHeader,
          child: Scaffold(
            body: ListView(
              key: const ValueKey('list'),
              children: [for (var i = 0; i < 60; i++) Text('row $i')],
            ),
          ),
        ),
      ),
    );
    return chosen;
  }

  testWidgets('the window width decides where navigation is', (t) async {
    await pump(t, 599);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('LOGO'), findsOneWidget);

    await pump(t, 600);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('MARK'), findsOneWidget);
    final icon = t.getCenter(find.byIcon(Icons.photo_library));
    final label = t.getCenter(find.text('Photos'));
    expect(label.dy, greaterThan(icon.dy), reason: 'icon above label');

    await pump(t, 1199);
    expect(find.byType(NavigationRail), findsOneWidget);

    await pump(t, 1200);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(NavigationDrawer), findsOneWidget);
    expect(find.text('LOGO'), findsOneWidget);
    expect(
      t.getCenter(find.text('Photos')).dy,
      moreOrLessEquals(t.getCenter(find.byIcon(Icons.photo_library)).dy),
      reason: 'icon beside label',
    );
  });

  for (final width in [390.0, 900.0, 1360.0]) {
    testWidgets('navigates at $width', (t) async {
      final handle = t.ensureSemantics();
      final chosen = await pump(t, width);
      await t.tap(find.text('Albums'));
      expect(chosen, [1]);
      if (width > 700) {
        expect(
          t.getSemantics(find.text('Photos')),
          isSemantics(isSelected: true, hasTapAction: true),
        );
        expect(
          t.getSemantics(find.text('Albums')),
          isSemantics(isSelected: false, hasTapAction: true),
        );
      }
      handle.dispose();
    });

    testWidgets('search and actions are offered at $width', (t) async {
      var searched = 0;
      await pump(t, width, onSearch: () => searched++);
      await t.tap(find.text('Describe a photo'));
      expect(searched, 1);
      expect(find.byTooltip('Settings'), findsOneWidget);

      await pump(t, width, search: false);
      expect(find.text('Describe a photo'), findsNothing);
      expect(find.byTooltip('Settings'), findsOneWidget);
    });

    for (final brightness in Brightness.values) {
      testWidgets('holds at 200% text size, $width ${brightness.name}', (
        t,
      ) async {
        await pump(t, width, textScale: 2, brightness: brightness);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('holds in a low window, $width', (t) async {
      await pump(t, width, height: 320, textScale: 2);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('on a phone the logo leaves while scrolling, search stays', (
    t,
  ) async {
    await pump(t, 390);
    double top() => t.getTopLeft(find.text('Describe a photo')).dy;
    final atRest = top();

    await t.drag(find.byKey(const ValueKey('list')), const Offset(0, -300));
    await t.pumpAndSettle();
    expect(top(), lessThan(atRest - 40));
    expect(find.text('LOGO').hitTestable(), findsNothing);

    await t.drag(find.byKey(const ValueKey('list')), const Offset(0, 60));
    await t.pumpAndSettle();
    expect(top(), atRest);
  });

  testWidgets('a page inside a section has no header on a phone only', (
    t,
  ) async {
    await pump(t, 390, showHeader: false);
    expect(find.text('LOGO'), findsNothing);
    expect(find.text('Describe a photo'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);

    await pump(t, 1360, showHeader: false);
    expect(find.text('Describe a photo'), findsOneWidget);
  });

  testWidgets('search is a Material search bar that acts as a button', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    var searched = 0;
    await pump(t, 1360, onSearch: () => searched++);
    expect(find.byType(SearchBar), findsOneWidget);
    expect(
      find.semantics.byLabel('Describe a photo'),
      isSemantics(isButton: true, hasTapAction: true),
    );
    // Its edge, not only the words.
    await t.tapAt(t.getTopLeft(find.byType(SearchBar)) + const Offset(30, 8));
    expect(searched, 1);
    handle.dispose();
  });

  testWidgets('content sits on the panel', (t) async {
    await pump(t, 1360);
    final context = t.element(find.byKey(const ValueKey('list')));
    final theme = Theme.of(context);
    expect(theme.scaffoldBackgroundColor, theme.colorScheme.surface);
  });

  testWidgets('a column of settings stays readable on a wide window', (
    t,
  ) async {
    for (final (width, wanted) in [(1360.0, 640.0), (390.0, 390.0)]) {
      t.view
        ..physicalSize = Size(width, 800)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: nenapuTheme(Brightness.light),
          home: const Scaffold(
            body: PageColumn(children: [ListTile(title: Text('Backup'))]),
          ),
        ),
      );
      expect(t.getSize(find.byType(ListTile)).width, wanted);
      expect(
        t.getCenter(find.byType(ListTile)).dx,
        moreOrLessEquals(width / 2),
      );
    }
  });
}
