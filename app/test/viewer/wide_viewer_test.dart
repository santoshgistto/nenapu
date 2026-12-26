import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/backup/backup_controller.dart';
import 'package:nenapu/src/router.dart';

import '../fake_server.dart';
import '../signed_in.dart';

/// The viewer in a window with room beside the photo.
void main() {
  Future<ProviderContainer> open(
    WidgetTester t, {
    Size window = const Size(1360, 800),
    bool phone = true,
    bool knowsTrash = true,
  }) async {
    final server = FakeServer()
      ..knowsTrash = knowsTrash
      ..assets.addAll([
        for (var i = 0; i < 3; i++)
          FakeServer.assetJson(
            'a$i',
            takenAt: '2024-03-0${9 - i} 10:00:00.000Z',
          ),
      ]);
    final c = await pumpSignedInApp(
      t,
      server,
      window: window,
      overrides: [backupSupportedProvider.overrideWithValue(phone)],
    );
    c.read(routerProvider).push(Routes.asset('a0'));
    await t.pumpAndSettle();
    return c;
  }

  final panel = find.byKey(const ValueKey('details panel'));
  Finder inPanel(String text) =>
      find.descendant(of: panel, matching: find.textContaining(text));

  for (final window in const [Size(1360, 800), Size(768, 1024)]) {
    testWidgets('actions are at the top right, ${window.width}', (t) async {
      await open(t, window: window);
      for (final label in ['Details', 'Delete']) {
        final at = t.getRect(find.byTooltip(label));
        expect(at.center.dy, lessThan(60));
        expect(at.left, greaterThan(window.width / 2));
        expect(at.shortestSide, greaterThanOrEqualTo(40));
      }
      expect(find.text('Delete'), findsNothing, reason: 'icons only');
    });
  }

  testWidgets('details stay beside the photo and follow it', (t) async {
    await open(t);
    final wide = t.getSize(find.byType(PageView)).width;
    await t.tap(find.byTooltip('Details'));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(inPanel('9 March 2024'), findsOneWidget);
    expect(t.getSize(find.byType(PageView)).width, lessThan(wide - 200));
    expect(
      t.getRect(find.byTooltip('Delete')).right,
      lessThanOrEqualTo(t.getRect(panel).left),
    );

    await t.tap(find.byTooltip('Next'));
    await t.pumpAndSettle();
    expect(inPanel('8 March 2024'), findsOneWidget);

    await t.tap(find.byTooltip('Close details'));
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(find.textContaining('8 March 2024'), findsOneWidget);
  });

  testWidgets('Escape closes the details first, then the photo', (t) async {
    final c = await open(t);
    await t.tap(find.byTooltip('Details'));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(c.read(routerProvider).state.uri.path, Routes.asset('a0'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(c.read(routerProvider).state.uri.path, Routes.timeline);
  });

  testWidgets('arrow keys still turn after using the panel', (t) async {
    await open(t);
    await t.tap(find.byTooltip('Details'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Close details'));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(find.textContaining('8 March 2024'), findsOneWidget);
  });

  testWidgets('a phone has the actions at the bottom, details in a sheet', (
    t,
  ) async {
    await open(t, window: const Size(400, 800), knowsTrash: false);
    expect(t.getCenter(find.byTooltip('Details')).dy, greaterThan(700));
    await t.tap(find.byTooltip('Details'));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(panel, findsNothing);
    await t.tapAt(const Offset(200, 100));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Delete'));
    await t.pumpAndSettle();
    expect(find.textContaining('copy on this phone'), findsOneWidget);
  });

  testWidgets('in a browser, deleting does not speak of "this phone"', (
    t,
  ) async {
    await open(t, phone: false, knowsTrash: false);
    await t.tap(find.byTooltip('Delete'));
    await t.pumpAndSettle();
    expect(find.textContaining('this phone'), findsNothing);
    expect(find.textContaining('your phone'), findsOneWidget);
  });

  testWidgets('the panel holds at 200% text size in a low window', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await open(t, window: const Size(760, 420));
    await t.tap(find.byTooltip('Details'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
