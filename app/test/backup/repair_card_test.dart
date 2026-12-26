import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/backup/backup_controller.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/backup/repair_card.dart';
import 'package:nenapu/src/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_server.dart';
import '../signed_in.dart';
import 'backup_fakes.dart';
import 'backup_screen_test.dart' show settle;

String _sha(String content) => sha256.convert(content.codeUnits).toString();

void main() {
  late FakeLibrary library;
  late FakeRepairServer server;
  late MemoryBackupStore store;

  setUp(() {
    library = FakeLibrary();
    server = FakeRepairServer();
    store = MemoryBackupStore();
  });

  Future<void> backedUp(List<String> ids) async {
    await store.addPending(ids);
    for (final id in ids) {
      library.add(id);
      library.held[id] = 'whole $id';
      final sha = _sha('blank $id');
      server.photos[sha] = ExistsResult(
        exists: true,
        id: 'r-$id',
        sha256: sha,
        preview: true,
        knowsDetails: true,
      );
      await store.update(
        (await store.get(id))!.copyWith(state: BackupState.done, sha256: sha),
      );
    }
  }

  Future<ProviderContainer> open(
    WidgetTester t, {
    Map<String, Object> settings = const {},
    bool onWifi = true,
    Size window = const Size(390, 844),
  }) async {
    SharedPreferences.setMockInitialValues({
      'backup.enabled': true,
      ...settings,
    });
    late ProviderContainer container;
    await t.runAsync(() async {
      container = await pumpSignedInApp(
        t,
        FakeServer(),
        window: window,
        overrides: backupOverrides(
          library: library,
          uploader: FakeUploader(),
          store: store,
          onWifi: onWifi,
          repairServer: server,
        ),
      );
    });
    container.read(routerProvider).go(Routes.backup);
    await settle(t);
    return container;
  }

  /// Each file is read off the main thread, which takes real time.
  Future<void> work(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await settle(t);
    }
  }

  Future<void> tap(WidgetTester t, String label) async {
    final button = find.widgetWithText(FilledButton, label);
    await t.ensureVisible(button);
    await t.pump();
    await t.tap(button);
    await work(t);
  }

  testWidgets('offers, runs, and says what came of it', (t) async {
    library.location = false;
    await backedUp(['a', 'b']);
    await open(t);
    expect(find.text('Complete your backup'), findsOneWidget);
    expect(find.textContaining('2 to check'), findsOneWidget);
    expect(find.text('Locations are not backed up'), findsNothing);
    expect(server.sent, isEmpty, reason: 'nothing before Start');
    expect(library.locationRequests, 0);

    await tap(t, 'Start');
    expect(library.locationRequests, 1);
    expect(server.sent, {'r-a': 'whole a', 'r-b': 'whole b'});
    expect(find.text('Your backup is complete'), findsOneWidget);
    // The server had no date at all, so both got one.
    expect(find.textContaining('2 completed'), findsOneWidget);

    await tap(t, 'Close');
    expect(find.text('Your backup is complete'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('backup.completing'), isTrue);
    expect(prefs.getBool('backup.completionSeen'), isTrue);
  });

  testWidgets('carries on by itself after a restart', (t) async {
    await backedUp(['a']);
    await open(t, settings: {'backup.completing': true});
    await work(t);
    expect(server.sent, {'r-a': 'whole a'});
  });

  testWidgets('keeps to Wi-Fi, and shows how far it is', (t) async {
    await backedUp(['a', 'b', 'c', 'd']);
    await store.update((await store.get('a'))!.copyWith(looked: Looked.all));
    final container = await open(
      t,
      onWifi: false,
      settings: {'backup.completing': true},
    );
    expect(server.sent, isEmpty);
    expect(find.text('Completing your backup'), findsOneWidget);
    expect(find.textContaining('1 of 4 checked'), findsOneWidget);
    expect(find.text('Waiting for Wi-Fi'), findsOneWidget);

    (container.read(networkControllerProvider.notifier) as FakeNetwork).set(
      true,
    );
    await work(t);
    expect(server.sent, hasLength(3));
  });

  testWidgets('losing Wi-Fi stops it after what is being sent', (t) async {
    await backedUp(['a', 'b', 'c', 'd', 'e', 'f']);
    late final ProviderContainer container;
    server.before = (r) {
      if (!r.startsWith('complete')) return;
      (container.read(networkControllerProvider.notifier) as FakeNetwork).set(
        false,
      );
    };
    container = await open(t, onWifi: false);
    (container.read(networkControllerProvider.notifier) as FakeNetwork).set(
      true,
    );
    await settle(t);
    await tap(t, 'Start');
    expect(server.sent, hasLength(2));
    expect(find.text('Waiting for Wi-Fi'), findsOneWidget);
  });

  testWidgets('no card with nothing to do, or on an older server', (t) async {
    await open(t);
    expect(find.byType(RepairCard), findsOneWidget);
    expect(find.text('Complete your backup'), findsNothing);
    expect(find.text('Your backup is complete'), findsNothing);
  });

  testWidgets('no card on an older server', (t) async {
    server.knowsDetails = false;
    await backedUp(['a']);
    await open(t);
    expect(find.text('Complete your backup'), findsNothing);
  });

  for (final window in const [Size(390, 844), Size(1360, 900)]) {
    testWidgets('fits ${window.width} at 200% text', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      library.location = false;
      library.allowsLocation = false;
      await backedUp(['a']);
      await open(t, window: window);
      expect(find.text('Complete your backup'), findsOneWidget);
      expect(t.takeException(), isNull);
      await tap(t, 'Start');
      expect(
        find.text('Your backup is complete', skipOffstage: false),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    });
  }

  test('the numbers at the end', () {
    expect(
      repairSummary(
        const RepairCounts(
          completed: 1612,
          dated: 1,
          previewed: 34,
          gone: 5,
          refused: 1,
        ),
      ),
      '1,612 completed, 1 date corrected, 34 previews added, '
      '5 no longer on this phone, 1 left as it was.',
    );
    expect(repairSummary(const RepairCounts()), 'Nothing was missing.');
  });
}
