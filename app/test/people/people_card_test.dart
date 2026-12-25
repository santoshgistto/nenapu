import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/indexing/image_model_source.dart';
import 'package:nenapu/src/indexing/index_controller.dart';
import 'package:nenapu/src/indexing/scan_controller.dart';
import 'package:nenapu/src/people/people.dart';
import 'package:nenapu/src/people/people_card.dart';
import 'package:nenapu/src/people/people_controller.dart';
import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backup/backup_fakes.dart';
import '../backup/backup_screen_test.dart' show settle;
import '../fake_server.dart';
import '../indexing/indexing_fakes.dart';
import '../signed_in.dart';
import 'fake_people.dart';
import 'people_fakes.dart';

/// The search index's model, which can take its time to load.
class _SearchModels implements ImageModelSource {
  Completer<void>? hold;
  final embedder = FakeEmbedder();

  @override
  Future<bool> downloaded() async => true;

  @override
  Future<Embedder> load({
    void Function(int received, int total)? onProgress,
  }) async {
    await hold?.future;
    return embedder;
  }
}

void main() {
  late FakeServer server;
  late FakeLibrary library;
  late MemoryBackupStore store;
  late FakeFaceModels models;
  late _SearchModels searchModels;

  setUp(() {
    server = FakeServer();
    library = FakeLibrary();
    store = MemoryBackupStore();
    models = FakeFaceModels();
    searchModels = _SearchModels();
  });

  const on = {'people.enabled.${FakeServer.userId}': true};

  Future<ProviderContainer> open(
    WidgetTester t, {
    bool onWifi = true,
    bool supported = true,
    Map<String, Object> settings = const {},
  }) async {
    SharedPreferences.setMockInitialValues(settings);
    late ProviderContainer container;
    await t.runAsync(() async {
      container = signedInContainer(
        server,
        overrides: <Override>[
          ...backupOverrides(
            library: library,
            uploader: FakeUploader(),
            store: store,
            onWifi: onWifi,
          ),
          indexSupportedProvider.overrideWithValue(supported),
          imageModelSourceProvider.overrideWithValue(searchModels),
          imagePrepareProvider.overrideWithValue(fakePrepare),
          faceModelSourceProvider.overrideWithValue(models),
        ],
      );
      addTearDown(container.dispose);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: PeopleCard())),
        ),
      );
    });
    await settle(t);
    return container;
  }

  /// Photos whose only copy is on the server.
  void seed(int count, {int done = 0}) {
    for (var i = 0; i < count; i++) {
      server.assets.add(
        FakeServer.assetJson('a$i')..['face_state'] = i < done ? 'done' : '',
      );
      server.indexThumbs['a$i'] = [1, 2, 3];
    }
  }

  Future<void> tapSwitch(WidgetTester t) async {
    await t.tap(find.widgetWithText(SwitchListTile, 'Group people'));
    await t.pumpAndSettle();
  }

  testWidgets('off by default; turning it on says what happens', (t) async {
    seed(2);
    await open(t);
    expect(models.loads, 0);

    await tapSwitch(t);
    expect(find.textContaining('39 MB'), findsOneWidget);
    expect(find.textContaining('your own server'), findsOneWidget);
    await t.tap(find.text('Turn on'));
    await settle(t);

    expect(server.faces.keys, ['a0', 'a1']);
    expect(find.text('2 of 2 photos'), findsOneWidget);
    final face = server.faces['a0']!.single as Map;
    expect(face['box'], [0.1, 0.2, 0.3, 0.4]);
    expect((face['pixels'], face['score']), (120, 0.9));
  });

  testWidgets('videos are not looked at or counted', (t) async {
    seed(1);
    server.assets.add(FakeServer.assetJson('v', kind: 'video'));
    await open(t, settings: on);

    expect(server.faces.keys, ['a0']);
    expect(find.text('1 of 1 photos'), findsOneWidget);
  });

  testWidgets('a photo without faces is sent once and is done', (t) async {
    seed(1);
    server.fileBytes = utf8.encode('empty');
    final container = await open(t, settings: on);
    expect(server.faces['a0'], isEmpty);

    await t.runAsync(container.read(faceScanProvider.notifier).evaluate);
    expect(models.reader.reads, 1);
  });

  testWidgets('the server copy it reads is the large one', (t) async {
    seed(1);
    await open(t, settings: on);
    expect(server.indexThumbRequests, isEmpty);
    expect(server.faces, hasLength(1));
  });

  testWidgets('a photo on the phone needs no download, others wait for '
      'Wi-Fi', (t) async {
    seed(2);
    models.onDevice = true;
    library.add('local0');
    await store.addPending(['local0']);
    await store.update(
      (await store.get('local0'))!.copyWith(
        sha256: server.assets[0]['sha256'] as String,
        state: BackupState.done,
      ),
    );
    await open(t, onWifi: false, settings: on);

    expect(server.faces.keys, ['a0']);
    expect(find.text('1 of 2 photos · Waiting for Wi-Fi'), findsOneWidget);
    expect(
      server.requests.where((r) => r.url.path.startsWith('/api/files/assets')),
      isEmpty,
    );
  });

  testWidgets('one that cannot be read is left out and the rest go on', (
    t,
  ) async {
    seed(3);
    server.assets[1]['preview'] = '';
    await open(t, settings: on);

    expect(server.faces.keys, ['a0', 'a2']);
    expect(find.text('1 could not be read and was left out'), findsOneWidget);
  });

  testWidgets('turned off: the photo in hand is not sent', (t) async {
    seed(2);
    models.reader.hold = Completer<void>();
    final container = await open(t, settings: on);
    expect(models.reader.reads, 1);

    await t.runAsync(
      () => container.read(peopleEnabledProvider.notifier).set(false),
    );
    models.reader.hold!.complete();
    await settle(t);

    expect(server.faces, isEmpty);
    expect(models.reader.reads, 1);
    expect(models.reader.closed, isTrue);
  });

  testWidgets('Keep turns it off and deletes nothing', (t) async {
    seed(1);
    await open(t, settings: on);
    await tapSwitch(t);
    expect(find.textContaining('another phone'), findsOneWidget);
    await t.tap(find.text('Keep'));
    await settle(t);

    expect(server.faceDeletions, 0);
    expect(server.faces, hasLength(1));
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('Cancel changes nothing', (t) async {
    seed(1);
    await open(t, settings: on);
    await tapSwitch(t);
    await t.tap(find.text('Cancel'));
    await settle(t);
    expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);
  });

  testWidgets('Delete all stops first, then deletes', (t) async {
    seed(3);
    models.reader.hold = Completer<void>();
    await open(t, settings: on);
    await tapSwitch(t);
    await t.tap(find.text('Delete all'));
    await t.pump();
    expect(server.faceDeletions, 0, reason: 'a photo is still being read');

    models.reader.hold!.complete();
    await settle(t);
    expect(server.faceDeletions, 1);
    expect(server.faces, isEmpty, reason: 'nothing came after it');
    expect(find.text('All face data was deleted.'), findsOneWidget);
  });

  testWidgets('after Delete all, nobody is shown any more', (t) async {
    seed(1);
    final people = FakePeople(server)..add('p1', 'Amma', ['a0']);
    final container = await open(t, settings: on);
    container.listen(peopleProvider, (_, _) {});
    await settle(t);
    expect(container.read(peopleProvider).value, hasLength(1));
    server.onFacesDeleted = people.people.clear;
    await tapSwitch(t);
    await t.tap(find.text('Delete all'));
    await settle(t);
    expect(container.read(peopleProvider).value, isEmpty);
  });

  testWidgets('Delete all does not wait for the download', (t) async {
    seed(1);
    models.hold = Completer<void>();
    await open(t, settings: on);
    await tapSwitch(t);
    await t.tap(find.text('Delete all'));
    await settle(t);
    expect(server.faceDeletions, 1);
    models.hold!.complete();
    await settle(t);
    expect(server.faces, isEmpty);
  });

  testWidgets('one photo the model fails on does not stop the rest', (t) async {
    seed(3);
    models.reader.failures = 1;
    await open(t, settings: on);
    expect(server.faces.keys, ['a1', 'a2']);
    expect(find.text('1 could not be read and was left out'), findsOneWidget);
  });

  testWidgets('a model that always fails says so', (t) async {
    seed(15);
    models.reader.failures = 100;
    await open(t, settings: on);
    expect(find.text('Try again'), findsOneWidget);
    expect(server.faces, isEmpty);
  });

  testWidgets('on for one account is not on for another', (t) async {
    seed(1);
    await open(t, settings: {'people.enabled.somebodyelse': true});
    expect(models.loads, 0);
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('a deletion that fails says so', (t) async {
    seed(1);
    server.refusesFaceDeletion = true;
    await open(t, settings: on);
    await tapSwitch(t);
    await t.tap(find.text('Delete all'));
    await settle(t);
    expect(find.textContaining("couldn't be deleted"), findsOneWidget);
  });

  testWidgets('finished: the model is freed, and not loaded again for '
      'photos that cannot be read', (t) async {
    seed(3);
    server.assets[1]['preview'] = '';
    final container = await open(t, settings: on);
    expect(find.text('1 could not be read and was left out'), findsOneWidget);
    expect(models.reader.closed, isTrue);
    expect(models.loads, 1);

    await t.runAsync(container.read(faceScanProvider.notifier).evaluate);
    await settle(t);
    expect(models.loads, 1);
    expect(find.text('1 could not be read and was left out'), findsOneWidget);

    // A new photo is worth it.
    server.assets.add(FakeServer.assetJson('new')..['face_state'] = '');
    await t.runAsync(container.read(faceScanProvider.notifier).evaluate);
    await settle(t);
    expect(models.loads, 2);
    expect(server.faces.keys, ['a0', 'a2', 'new']);
    expect(models.reader.reads, 3);
  });

  testWidgets('held: both stop, give back their memory, and go on later', (
    t,
  ) async {
    seed(3);
    models.reader.hold = Completer<void>();
    final container = await open(t, settings: on);
    expect(models.reader.reads, 1);

    container.read(scansHeldProvider.notifier).set(true);
    models.reader.hold!.complete();
    await settle(t);
    expect(models.reader.reads, 1);
    expect(models.reader.closed, isTrue);

    container.read(scansHeldProvider.notifier).set(false);
    await settle(t);
    expect(server.faces, hasLength(3));
  });

  testWidgets('the test report is offered once it is on', (t) async {
    seed(1);
    await open(t);
    expect(find.text('Test report'), findsNothing);
    await tapSwitch(t);
    await t.tap(find.text('Turn on'));
    await settle(t);
    expect(find.text('Test report'), findsOneWidget);
  });

  testWidgets('waits while the search index is at work', (t) async {
    seed(2);
    searchModels.hold = Completer<void>();
    await open(t, settings: {...on, 'index.enabled': true});

    expect(models.reader.reads, 0);
    expect(
      find.text('0 of 2 photos · Waiting for the search index'),
      findsOneWidget,
    );

    searchModels.hold!.complete();
    await settle(t);
    expect(server.embeddings, hasLength(2));
    expect(server.faces, hasLength(2));
    expect(find.text('2 of 2 photos'), findsOneWidget);
  });

  testWidgets('makes way when the search index starts', (t) async {
    seed(3);
    models.reader.hold = Completer<void>();
    searchModels.hold = Completer<void>();
    final container = await open(t, settings: on);
    expect(models.reader.reads, 1);

    await t.runAsync(
      () => container.read(indexEnabledProvider.notifier).set(true),
    );
    await settle(t);
    models.reader.hold!.complete();
    await settle(t);
    expect(models.reader.reads, 1, reason: 'the index has the turn');

    searchModels.hold!.complete();
    await settle(t);
    expect(server.faces, hasLength(3));
  });

  testWidgets('an older server is told apart from a failure', (t) async {
    seed(1);
    server.knowsPeople = false;
    await open(t, settings: on);
    expect(find.text('Update your server to use this'), findsOneWidget);
    expect(models.loads, 0);
  });

  testWidgets('absent where photos cannot be looked at', (t) async {
    await open(t, supported: false, settings: on);
    expect(find.text('Group people'), findsNothing);
  });
}
