import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/ai_spike/spike_screen.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backup/backup_fakes.dart';
import '../fake_server.dart';
import '../signed_in.dart';

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 14; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await t.pump();
  }
  await t.pumpAndSettle();
}

void main() {
  testWidgets('a long press on the Backup title opens the model test', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(() async {
      final container = await pumpSignedInApp(
        t,
        FakeServer(),
        overrides: backupOverrides(
          library: FakeLibrary(),
          uploader: FakeUploader(),
          store: MemoryBackupStore(),
          onWifi: true,
          supported: true,
        ),
      );
      container.read(routerProvider).go(Routes.backup);
    });
    await settle(t);
    expect(find.byType(SpikeScreen), findsNothing);

    await t.longPress(
      find.descendant(of: find.byType(AppBar), matching: find.text('Backup')),
    );
    await settle(t);

    expect(find.byType(SpikeScreen), findsOneWidget);
    expect(find.text('Run the test'), findsOneWidget);
  });

  test('median of an odd and an even number of timings', () {
    expect(median([30, 10, 20]), 20);
    expect(median([40, 10, 20, 30]), 25);
  });
}
