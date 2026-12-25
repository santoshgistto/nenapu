import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/indexing/index_controller.dart';
import 'package:nenapu/src/indexing/scan_controller.dart';
import 'package:nenapu/src/people/people_controller.dart';
import 'package:nenapu/src/report/phone.dart';
import 'package:nenapu/src/report/report_controller.dart';
import 'package:nenapu/src/report/report_screen.dart';
import 'package:nenapu_media/nenapu_media.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backup/backup_fakes.dart';
import '../backup/backup_screen_test.dart' show settle;
import '../fake_server.dart';
import '../people/people_fakes.dart';
import '../signed_in.dart';
import 'report_fakes.dart';

void main() {
  late FakeServer server;
  late MixedLibrary library;
  late FakeFaceModels models;
  late FakePhone phone;
  late Map<String, String> shared;
  late bool sharingFails;

  setUp(() {
    server = FakeServer();
    library = MixedLibrary();
    models = FakeFaceModels()..onDevice = true;
    phone = FakePhone();
    shared = {};
    sharingFails = false;
    for (var i = 0; i < 4; i++) {
      library.add('local$i');
    }
  });

  Future<ProviderContainer> open(
    WidgetTester t, {
    bool supported = true,
  }) async {
    SharedPreferences.setMockInitialValues({});
    late ProviderContainer container;
    await t.runAsync(() async {
      container = signedInContainer(
        server,
        overrides: <Override>[
          ...backupOverrides(
            library: library,
            uploader: FakeUploader(),
            store: MemoryBackupStore(),
          ),
          indexSupportedProvider.overrideWithValue(supported),
          faceModelSourceProvider.overrideWithValue(models),
          phoneProvider.overrideWithValue(phone),
          facePicturesProvider.overrideWithValue(fakeCut),
          referencePortraitProvider.overrideWithValue(fakePortrait),
          sharePageProvider.overrideWithValue((name, page) async {
            if (sharingFails) throw StateError('no');
            shared[name] = page;
          }),
        ],
      );
      addTearDown(container.dispose);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ReportScreen()),
        ),
      );
    });
    await settle(t);
    return container;
  }

  testWidgets('tests the photos, shows the result and shares it', (t) async {
    final container = await open(t);
    expect(find.textContaining('nothing is stored'), findsOneWidget);
    await t.tap(find.text('Start test'));
    await settle(t);

    expect(find.text('4 photos, 4 faces'), findsOneWidget);
    expect(find.text('1 person'), findsOneWidget);
    expect(server.triedFaces, hasLength(4));
    expect(server.faces, isEmpty, reason: 'nothing is stored');
    expect(phone.awake, isFalse);
    expect(container.read(scansHeldProvider), isFalse);

    await t.tap(find.text('Share with faces'));
    await settle(t);
    expect(shared['nenapu-test-report.html'], contains('image/jpeg'));
    await t.tap(find.text('Share numbers only'));
    await settle(t);
    expect(shared['nenapu-test-numbers.html'], isNot(contains('image/jpeg')));
  });

  testWidgets('holds the scans and the screen while it works', (t) async {
    final container = await open(t);
    models.reader.hold = Completer<void>();
    await t.tap(find.text('Start test'));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    expect(models.reader.reads, 1);
    expect(phone.awake, isTrue);
    expect(container.read(scansHeldProvider), isTrue);

    // Leaving the page.
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SizedBox.shrink(),
      ),
    );
    models.reader.hold!.complete();
    await settle(t);
    expect(models.reader.reads, lessThan(3));
    expect(models.reader.closed, isTrue);
    expect(phone.awake, isFalse);
    expect(container.read(scansHeldProvider), isFalse);
  });

  testWidgets('charging: asks first', (t) async {
    phone.charging = true;
    await open(t);
    await t.tap(find.text('Start test'));
    await settle(t);
    expect(find.text('The phone is charging'), findsOneWidget);
    expect(models.loads, 0);

    // Still plugged in.
    await t.tap(find.text('Unplugged, start'));
    await settle(t);
    expect(models.loads, 0);

    await t.tap(find.text('Start without the battery'));
    await settle(t);
    expect(find.textContaining('the phone was charging'), findsOneWidget);
    expect(find.text('4 photos, 4 faces'), findsOneWidget);
  });

  testWidgets('the long test, finished early', (t) async {
    await open(t);
    await t.tap(find.text('Start 15-minute test'));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    expect(find.textContaining('15 minutes left'), findsOneWidget);
    await t.tap(find.text('Finish now'));
    await settle(t);
    expect(find.text('4 photos, 4 faces'), findsOneWidget);
    expect(server.triedFaces, hasLength(4));
  });

  testWidgets('an older server: measurements without groups', (t) async {
    server.knowsTrying = false;
    await open(t);
    await t.tap(find.text('Start test'));
    await settle(t);
    expect(find.text('4 photos, 4 faces'), findsOneWidget);
    expect(
      find.text('No groups: The server has to be updated for this.'),
      findsOneWidget,
    );
  });

  testWidgets('says why it cannot start', (t) async {
    models.onDevice = false;
    await open(t);
    await t.tap(find.text('Start test'));
    await settle(t);
    expect(find.textContaining('not on this phone yet'), findsOneWidget);
    expect(models.loads, 0);

    models.onDevice = true;
    library.access = LocalPermission.denied;
    await t.tap(find.text('Start test'));
    await settle(t);
    expect(find.textContaining('may not look'), findsOneWidget);

    library.access = LocalPermission.granted;
    library.entries.clear();
    await t.tap(find.text('Start test'));
    await settle(t);
    expect(find.textContaining('no photos'), findsOneWidget);
  });

  testWidgets('sharing that fails says so', (t) async {
    sharingFails = true;
    await open(t);
    await t.tap(find.text('Start test'));
    await settle(t);
    await t.tap(find.text('Share numbers only'));
    await settle(t);
    expect(find.text("The page couldn't be shared."), findsOneWidget);
  });

  testWidgets('a browser is sent to the phone', (t) async {
    await open(t, supported: false);
    expect(find.text('Start test'), findsNothing);
    expect(find.textContaining('on your phone'), findsOneWidget);
  });
}
