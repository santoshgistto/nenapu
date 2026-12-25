import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

Future<void> _pump(WidgetTester t, Widget child, {bool still = false}) =>
    t.pumpWidget(
      MaterialApp(
        theme: nenapuTheme(Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: Center(child: child),
        ),
      ),
    );

/// Where [layer] of [pose] puts [point] after [ms].
Offset _at(NapiPose pose, int layer, int ms, Offset point) =>
    MatrixUtils.transformPoint(
      napiMovement(pose, layer, Duration(milliseconds: ms)),
      point,
    );

Matcher _near(double x, double y) =>
    within<Offset>(distance: 0.05, from: Offset(x, y));

void main() {
  test('Welcome waves its arm around the shoulder, then rests', () {
    const shoulder = Offset(96, 121);
    const above = Offset(96, 21);
    // 22 degrees at 12% of 2.9 seconds.
    expect(_at(NapiPose.welcome, 0, 348, shoulder), _near(96, 121));
    expect(
      _at(NapiPose.welcome, 0, 348, above),
      _near(
        96 + 100 * math.sin(22 * math.pi / 180),
        121 - 100 * math.cos(22 * math.pi / 180),
      ),
    );
    expect(_at(NapiPose.welcome, 0, 3000, above), _near(96, 21));
    // The body does not move.
    expect(_at(NapiPose.welcome, 3, 348, above), _near(96, 21));
  });

  test('Search moves the glass within the leaning body', () {
    const lean = 6 * math.pi / 180;
    // (143, 168) is what the body leans around; the glass has moved by
    // (-6, 3) at 30% of 2.4 seconds.
    expect(
      _at(NapiPose.search, 1, 720, const Offset(143, 168)),
      _near(
        143 - 6 * math.cos(lean) - 3 * math.sin(lean),
        168 - 6 * math.sin(lean) + 3 * math.cos(lean),
      ),
    );
  });

  test('Saved jumps with its check mark', () {
    const middle = Offset(252, 48);
    // Up by 12 at 37% of 1.55 seconds, twice over.
    for (final ms in [573, 573 + 1550]) {
      expect(_at(NapiPose.saved, 1, ms, middle), _near(252, 36));
      expect(_at(NapiPose.saved, 2, ms, middle), _near(252, 36));
    }
    expect(_at(NapiPose.saved, 0, 573, middle), _near(252, 48));
  });

  test('Loading bounces its dots one after the other, without end', () {
    const dot = Offset(240, 76);
    for (final round in [0, 1250, 125000]) {
      expect(_at(NapiPose.loading, 1, round + 350, dot), _near(240, 58));
      expect(_at(NapiPose.loading, 2, round + 490, dot), _near(240, 58));
      expect(_at(NapiPose.loading, 3, round + 630, dot), _near(240, 58));
    }
    // Each waits its turn.
    expect(_at(NapiPose.loading, 3, 200, dot), _near(240, 76));
  });

  for (final pose in NapiPose.values) {
    testWidgets('${pose.name} loads its drawing', (t) async {
      await t.runAsync(() => loadNapi(pose));
      await _pump(t, Napi(pose));
      expect(find.byKey(const ValueKey('napi drawing')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('comes to rest by itself', (t) async {
    await _pump(t, const Napi(NapiPose.saved));
    expect(t.hasRunningAnimations, isTrue);
    await t.pumpAndSettle();
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('stays still when the device asks for less motion', (t) async {
    await _pump(t, const Napi(NapiPose.loading), still: true);
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('a quick wait shows nothing, a longer one shows Napi', (t) async {
    double opacity() => t
        .widget<FadeTransition>(
          find.descendant(
            of: find.byType(NapiLoading),
            matching: find.byType(FadeTransition),
          ),
        )
        .opacity
        .value;
    final semantics = t.ensureSemantics();
    await _pump(t, const NapiLoading());
    await t.pump(const Duration(milliseconds: 300));
    expect(opacity(), 0);
    await t.pump(const Duration(milliseconds: 500));
    expect(opacity(), 1);
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    semantics.dispose();
  });
}
