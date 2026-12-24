import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/backup/backup_controller.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/indexing/image_model_source.dart';
import 'package:nenapu/src/indexing/index_controller.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backup/backup_fakes.dart';
import '../backup/backup_screen_test.dart' show settle;
import '../fake_server.dart';
import '../signed_in.dart';
import 'indexing_fakes.dart';

class FakeModels implements ImageModelSource {
  bool onDevice = false;
  int loads = 0;
  Object? failure;

  /// When set, a download waits here after reporting half-way.
  Completer<void>? hold;
  final embedder = FakeEmbedder();

  @override
  Future<bool> downloaded() async => onDevice;

  @override
  Future<Embedder> load({
    void Function(int received, int total)? onProgress,
  }) async {
    loads++;
    if (failure != null) throw failure!;
    if (!onDevice) {
      onProgress?.call(93000000, ModelCatalog.image.bytes);
      await hold?.future;
      onDevice = true;
    }
    return embedder;
  }
}

void main() {
  late FakeServer server;
  late FakeLibrary library;
  late MemoryBackupStore store;
  late FakeModels models;

  setUp(() {
    server = FakeServer();
    library = FakeLibrary();
    store = MemoryBackupStore();
    models = FakeModels();
  });

  const on = {'index.enabled': true};

  Future<ProviderContainer> open(
    WidgetTester t, {
    bool onWifi = true,
    bool supported = true,
    Map<String, Object> settings = const {},
  }) async {
    SharedPreferences.setMockInitialValues(settings);
    late ProviderContainer container;
    await t.runAsync(() async {
      container = await pumpSignedInApp(
        t,
        server,
        overrides: <Override>[
          ...backupOverrides(
            library: library,
            uploader: FakeUploader(),
            store: store,
            onWifi: onWifi,
          ),
          indexSupportedProvider.overrideWithValue(supported),
          imageModelSourceProvider.overrideWithValue(models),
          imagePrepareProvider.overrideWithValue(fakePrepare),
        ],
      );
    });
    container.read(routerProvider).go(Routes.settings);
    await settle(t);
    return container;
  }

  void seed(int count, {int done = 0}) {
    for (var i = 0; i < count; i++) {
      server.assets.add(
        FakeServer.assetJson('a$i')
          ..['index_state'] = i < done ? 'done' : 'pending',
      );
      server.indexThumbs['a$i'] = [1, 2, 3];
    }
  }

  int doneOnServer() =>
      server.assets.where((a) => a['index_state'] == 'done').length;

  testWidgets('off by default: nothing is downloaded or indexed', (t) async {
    seed(3);
    await open(t);

    expect(find.text('Search index'), findsOneWidget);
    expect(
      find.text('Find photos by describing what is in them.'),
      findsOneWidget,
    );
    expect(models.loads, 0);
    expect(server.embeddings, isEmpty);
  });

  testWidgets('turning it on asks first, naming the download size', (t) async {
    seed(3);
    await open(t);

    await t.tap(find.widgetWithText(SwitchListTile, 'Search index'));
    await t.pumpAndSettle();
    expect(find.textContaining('186 MB'), findsOneWidget);
    expect(models.loads, 0);

    await t.tap(find.widgetWithText(TextButton, 'Cancel'));
    await settle(t);
    expect(models.loads, 0);
    expect(server.embeddings, isEmpty);

    await t.tap(find.widgetWithText(SwitchListTile, 'Search index'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Turn on'));
    await settle(t);

    expect(models.loads, 1);
    expect(doneOnServer(), 3);
    expect(find.text('3 of 3 photos'), findsOneWidget);
  });

  testWidgets('turned on: indexes what is pending and shows the count', (
    t,
  ) async {
    seed(5, done: 2);
    await open(t, settings: on);

    expect(doneOnServer(), 5);
    expect(find.text('5 of 5 photos'), findsOneWidget);
  });

  testWidgets('everything indexed already: the model is not even loaded', (
    t,
  ) async {
    seed(2, done: 2);
    await open(t, settings: on);

    expect(models.loads, 0);
    expect(find.text('2 of 2 photos'), findsOneWidget);
  });

  testWidgets('shows the model download as it goes', (t) async {
    seed(1);
    models.hold = Completer<void>();
    await open(t, settings: on);

    expect(find.text('Downloading the model: 93 of 186 MB'), findsOneWidget);

    models.hold!.complete();
    await settle(t);
    expect(find.text('1 of 1 photos'), findsOneWidget);
  });

  testWidgets('off Wi-Fi: the model download waits, then runs on Wi-Fi', (
    t,
  ) async {
    seed(2);
    final container = await open(t, onWifi: false, settings: on);

    expect(models.loads, 0);
    expect(find.textContaining('Waiting for Wi-Fi'), findsOneWidget);

    (container.read(networkControllerProvider.notifier) as FakeNetwork).set(
      true,
    );
    await settle(t);

    expect(doneOnServer(), 2);
  });

  testWidgets('off Wi-Fi with the model on the phone: local photos are '
      'indexed, server copies wait', (t) async {
    seed(2);
    models.onDevice = true;
    // a0 was backed up from this phone; a1 came from elsewhere.
    library.add('local0');
    await store.addPending(['local0']);
    await store.update(
      (await store.get('local0'))!.copyWith(
        sha256: server.assets[0]['sha256'] as String,
        state: BackupState.done,
      ),
    );

    final container = await open(t, onWifi: false, settings: on);

    expect(server.assets[0]['index_state'], 'done');
    expect(server.assets[1]['index_state'], 'pending');
    expect(server.indexThumbRequests, isEmpty);
    expect(find.text('1 of 2 photos · Waiting for Wi-Fi'), findsOneWidget);

    (container.read(networkControllerProvider.notifier) as FakeNetwork).set(
      true,
    );
    await settle(t);

    expect(doneOnServer(), 2);
    expect(find.text('2 of 2 photos'), findsOneWidget);
  });

  testWidgets('photos that cannot be read are counted, not retried forever', (
    t,
  ) async {
    seed(3);
    server.indexThumbs.remove('a1');
    await open(t, settings: on);

    expect(doneOnServer(), 2);
    expect(find.text('2 of 3 photos'), findsOneWidget);
    expect(find.text('1 could not be read and was left out'), findsOneWidget);
  });

  testWidgets('a failed download says so and can be tried again', (t) async {
    seed(1);
    models.failure = ModelDownloadFailed(ModelCatalog.image, 503);
    await open(t, settings: on);

    expect(
      find.text('The model could not be downloaded. Try again.'),
      findsOneWidget,
    );

    models.failure = null;
    await t.tap(find.widgetWithText(OutlinedButton, 'Try again'));
    await settle(t);

    expect(doneOnServer(), 1);
  });

  testWidgets('turning it off stops indexing', (t) async {
    seed(2, done: 2);
    await open(t, settings: on);
    server.assets.add(FakeServer.assetJson('late'));

    await t.tap(find.widgetWithText(SwitchListTile, 'Search index'));
    await settle(t);

    expect(server.assets.last['index_state'], 'pending');
    expect(
      find.text('Find photos by describing what is in them.'),
      findsOneWidget,
    );
  });

  testWidgets('turning it off frees the model', (t) async {
    seed(1);
    await open(t, settings: on);
    expect(models.embedder.closed, isFalse);

    await t.tap(find.widgetWithText(SwitchListTile, 'Search index'));
    await settle(t);

    expect(models.embedder.closed, isTrue);
  });

  testWidgets('a server that stops answering says so', (t) async {
    seed(2);
    models.onDevice = true;
    await open(t);
    server.reachable = false;

    await t.tap(find.widgetWithText(SwitchListTile, 'Search index'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Turn on'));
    await settle(t);

    expect(
      find.text('The server could not be reached. Try again.'),
      findsOneWidget,
    );
  });

  testWidgets('an ended session pauses indexing', (t) async {
    seed(2);
    server.sessionExpired = true;
    await open(t, settings: on);

    expect(server.embeddings, isEmpty);
  });

  testWidgets('where indexing cannot run, the card is absent', (t) async {
    seed(2);
    await open(t, supported: false, settings: on);

    expect(find.text('Search index'), findsNothing);
    expect(models.loads, 0);
  });
}
