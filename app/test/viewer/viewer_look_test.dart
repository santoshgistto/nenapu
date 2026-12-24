import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu/src/viewer/viewer_screen.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../fake_server.dart';
import '../signed_in.dart';

/// What surrounds the picture in the viewer, and moving with buttons and
/// keys.
void main() {
  Future<ProviderContainer> open(
    WidgetTester t,
    String id, {
    Size window = const Size(400, 800),
  }) async {
    final server = FakeServer()
      ..assets.addAll([
        for (final (i, kind) in ['photo', 'photo', 'video', 'photo'].indexed)
          FakeServer.assetJson(
            'a$i',
            kind: kind,
            takenAt: '2024-03-0${9 - i} 10:00:00.000Z',
          ),
      ]);
    final c = await pumpSignedInApp(
      t,
      server,
      window: window,
      overrides: [
        videoPlayerBuilderProvider.overrideWithValue(
          (context, url) => const Text('playing'),
        ),
      ],
    );
    c.read(routerProvider).push(Routes.asset(id));
    await t.pumpAndSettle();
    return c;
  }

  Finder page(String id) => find.byKey(ValueKey('viewer-page-$id'));

  testWidgets('the date is at the top, the actions at the bottom', (t) async {
    await open(t, 'a0');
    expect(find.textContaining('9 March 2024'), findsOneWidget);
    expect(t.getCenter(find.textContaining('9 March 2024')).dy, lessThan(100));
    for (final label in ['Details', 'Delete']) {
      expect(find.text(label), findsOneWidget);
      expect(t.getCenter(find.byTooltip(label)).dy, greaterThan(700));
      final size = t.getSize(find.byTooltip(label));
      expect(size.shortestSide, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('the date follows the photo', (t) async {
    await open(t, 'a0');
    await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await t.pumpAndSettle();
    expect(find.textContaining('8 March 2024'), findsOneWidget);
  });

  testWidgets('a tap hides everything but the photo, another shows it', (
    t,
  ) async {
    await open(t, 'a0');
    Future<void> tap() async {
      await t.tapAt(const Offset(200, 400));
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
    }

    await tap();
    expect(find.byTooltip('Delete').hitTestable(), findsNothing);
    expect(find.byTooltip('Back').hitTestable(), findsNothing);
    await tap();
    expect(find.byTooltip('Delete').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Back').hitTestable(), findsOneWidget);
  });

  testWidgets('a video keeps its actions, clear of the player', (t) async {
    await open(t, 'a2');
    await t.tap(find.byTooltip('Play'));
    await t.pumpAndSettle();
    expect(
      t.getBottomLeft(find.text('playing')).dy,
      lessThan(t.getTopLeft(find.byTooltip('Delete')).dy),
    );
  });

  testWidgets('the web address follows the photo', (t) async {
    final sent = <Object?>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.navigation,
      (call) async {
        if (call.method == 'routeInformationUpdated') sent.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.navigation,
        null,
      ),
    );
    await open(t, 'a0');
    sent.clear();
    await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await t.pumpAndSettle();
    expect(sent.single, {
      'uri': Routes.asset('a1'),
      'state': null,
      // In place of the first, so Back still leaves the viewer.
      'replace': true,
    });
  });

  testWidgets('a notice does not cover the actions', (t) async {
    final c = await open(t, 'a0');
    showNotice(t.element(find.byType(PageView)), 'Saved to Nenapu.');
    await t.pumpAndSettle();
    expect(find.text('Saved to Nenapu.'), findsOneWidget);
    expect(find.byTooltip('Delete').hitTestable(), findsOneWidget);
    expect(c.read(routerProvider).state.uri.path, Routes.asset('a0'));
  });

  testWidgets('in a low window the actions move to the top', (t) async {
    await open(t, 'a0', window: const Size(800, 380));
    expect(t.getCenter(find.byTooltip('Delete')).dy, lessThan(70));
    expect(t.takeException(), isNull);
  });

  group('on a wide window', () {
    const wide = Size(1360, 800);

    testWidgets('buttons go to the next and the previous', (t) async {
      await open(t, 'a1', window: wide);
      await t.tap(find.byTooltip('Next'));
      await t.pumpAndSettle();
      expect(page('a2'), findsOneWidget);
      await t.tap(find.byTooltip('Previous'));
      await t.pumpAndSettle();
      expect(page('a1'), findsOneWidget);
    });

    testWidgets('there is no button past the ends', (t) async {
      await open(t, 'a0', window: wide);
      expect(find.byTooltip('Previous'), findsNothing);
      expect(find.byTooltip('Next'), findsOneWidget);
    });

    testWidgets('arrow keys move, Escape closes', (t) async {
      final c = await open(t, 'a0', window: wide);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
      expect(page('a1'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pumpAndSettle();
      expect(page('a0'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(c.read(routerProvider).state.uri.path, Routes.timeline);
    });

    testWidgets('moving on from a zoomed photo lets the next be swiped', (
      t,
    ) async {
      await open(t, 'a0', window: wide);
      final zoom = find.byType(InteractiveViewer);
      await t.tap(zoom);
      await t.pump(const Duration(milliseconds: 50));
      await t.tap(zoom);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
      await t.fling(find.byType(PageView), const Offset(-600, 0), 2000);
      await t.pumpAndSettle();
      expect(page('a2'), findsOneWidget);
    });
  });

  testWidgets('a phone has no buttons over the photo', (t) async {
    await open(t, 'a1');
    expect(find.byTooltip('Next'), findsNothing);
  });

  testWidgets('holds at 200% text size', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await open(t, 'a0', window: const Size(360, 640));
    expect(t.takeException(), isNull);
  });
}
