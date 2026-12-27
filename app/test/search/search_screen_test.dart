import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/backup/backup_controller.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/indexing/index_controller.dart';
import 'package:nenapu/src/search/search_controller.dart';
import 'package:nenapu/src/search/search_model_source.dart';
import 'package:nenapu/src/search/search_screen.dart';
import 'package:nenapu/src/viewer/viewer_screen.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../find_napi.dart';
import '../backup/backup_fakes.dart';
import '../backup/backup_screen_test.dart' show settle;
import '../fake_server.dart';
import '../indexing/indexing_fakes.dart';
import '../signed_in.dart';

class FakeSearchModels implements SearchModelSource {
  bool onDevice = true;
  int loads = 0;
  Object? failure;

  /// When set, a download waits here after reporting half-way.
  Completer<void>? hold;
  final embedder = FakeEmbedder();

  @override
  int get downloadBytes => 287679278;

  @override
  Future<bool> downloaded() async => onDevice;

  @override
  Future<Embedder> load({
    void Function(int received, int total)? onProgress,
  }) async {
    loads++;
    if (failure != null) throw failure!;
    if (!onDevice) {
      onProgress?.call(144000000, downloadBytes);
      await hold?.future;
      onDevice = true;
    }
    return embedder;
  }
}

void main() {
  late FakeServer server;
  late FakeSearchModels models;

  setUp(() {
    server = FakeServer();
    models = FakeSearchModels();
    for (var i = 0; i < 4; i++) {
      server.assets.add(FakeServer.assetJson('a$i'));
    }
    server.searchIndexed = 4;
  });

  Future<ProviderContainer> open(
    WidgetTester t, {
    bool onWifi = true,
    bool supported = true,
  }) async {
    SharedPreferences.setMockInitialValues({});
    late ProviderContainer container;
    await t.runAsync(() async {
      container = await pumpSignedInApp(
        t,
        server,
        overrides: <Override>[
          ...backupOverrides(
            library: FakeLibrary(),
            uploader: FakeUploader(),
            store: MemoryBackupStore(),
            onWifi: onWifi,
          ),
          indexSupportedProvider.overrideWithValue(supported),
          searchModelSourceProvider.overrideWithValue(models),
        ],
      );
    });
    await settle(t);
    return container;
  }

  Future<void> openSearch(WidgetTester t) async {
    await t.tap(find.text('Describe a photo'));
    await settle(t);
  }

  Future<void> type(WidgetTester t, String query) async {
    await t.enterText(find.byType(TextField), query);
    await t.testTextInput.receiveAction(TextInputAction.search);
    await settle(t);
  }

  /// The ids of the tiles on the search screen, in the order shown.
  List<String> shown(WidgetTester t) => [
    for (final e
        in find
            .descendant(
              of: find.byType(SearchScreen),
              matching: find.byWidgetPredicate(
                (w) =>
                    w.key is ValueKey<String> &&
                    (w.key! as ValueKey<String>).value.startsWith('tile-'),
              ),
            )
            .evaluate())
      (e.widget.key! as ValueKey<String>).value.substring(5),
  ];

  testWidgets('results appear in the order the server ranked them', (t) async {
    server.searchResults = ['a2', 'a0', 'a3'];
    await open(t);
    await openSearch(t);
    await type(t, 'Beach Sunset');

    expect(shown(t), ['a2', 'a0', 'a3']);
    expect(models.embedder.queries, ['Beach Sunset']);
    expect(server.searches.single['model_id'], ModelCatalog.modelId);
    expect(server.searches.single['vector'], hasLength(4096));
  });

  testWidgets('tapping a result opens it in the viewer', (t) async {
    server.searchResults = ['a2', 'a0'];
    await open(t);
    await openSearch(t);
    await type(t, 'cat');

    await t.tap(find.byKey(const ValueKey('tile-a2')).last);
    await settle(t);

    expect(find.byType(ViewerScreen), findsOneWidget);
  });

  testWidgets('a result that is deleted goes, and Undo brings it back', (
    t,
  ) async {
    server.searchResults = ['a2', 'a0'];
    await open(t);
    await openSearch(t);
    await type(t, 'cat');
    await t.tap(find.byKey(const ValueKey('tile-a2')).last);
    await settle(t);
    await t.tap(find.byTooltip('Delete'));
    await settle(t);
    expect(shown(t), ['a0']);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(shown(t), ['a2', 'a0']);
  });

  testWidgets('a result deleted since it was indexed is left out', (t) async {
    server.searchResults = ['gone', 'a1'];
    await open(t);
    await openSearch(t);
    await type(t, 'cat');

    expect(shown(t), ['a1']);
  });

  testWidgets('nothing indexed yet: says where to turn indexing on', (t) async {
    server.searchIndexed = 0;
    await open(t);
    await openSearch(t);
    await type(t, 'cat');

    expect(
      find.text(
        'Nothing is indexed yet. Turn on the search index in Settings.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('weak matches are put aside, not thrown away', (t) async {
    server
      ..searchResults = ['a0', 'a1', 'a2', 'a3']
      ..searchScores = [0.14, 0.12, 0.07, 0.02];
    await open(t);
    await openSearch(t);
    await type(t, 'cat');
    expect(find.byKey(const ValueKey('tile-a1')), findsOneWidget);
    expect(find.byKey(const ValueKey('tile-a2')), findsNothing);

    await t.tap(find.text('Show 2 weaker matches'));
    await settle(t);
    expect(find.byKey(const ValueKey('tile-a2')), findsOneWidget);
    // To choose the limit from real photos.
    for (final score in ['14', '12', '7', '2']) {
      expect(find.text(score), findsOneWidget);
    }
  });

  testWidgets('with weak ones only it says so', (t) async {
    server
      ..searchResults = ['a0']
      ..searchScores = [0.04];
    await open(t);
    await openSearch(t);
    await type(t, 'cat');
    expect(find.text('No good matches.'), findsOneWidget);
    expect(find.text('Show 1 weaker match'), findsOneWidget);
  });

  testWidgets('nothing comes back: No matches', (t) async {
    server.searchResults = [];
    await open(t);
    await openSearch(t);
    await type(t, 'cat');

    expect(find.text('No matches.'), findsOneWidget);
    expect(find.byNapi(NapiPose.search), findsOneWidget);
  });

  testWidgets('a server error offers a retry, which searches again', (t) async {
    server
      ..searchResults = ['a1']
      ..searchFails = true;
    await open(t);
    await openSearch(t);
    await type(t, 'cat');

    expect(
      find.text('The server could not search. Try again.'),
      findsOneWidget,
    );

    server.searchFails = false;
    await t.tap(find.widgetWithText(FilledButton, 'Try again'));
    await settle(t);

    expect(shown(t), ['a1']);
  });

  testWidgets('an empty search asks nothing of the model or the server', (
    t,
  ) async {
    await open(t);
    await openSearch(t);
    await type(t, '   ');

    expect(models.loads, 0);
    expect(server.searches, isEmpty);
  });

  testWidgets('first use asks before downloading, naming the size', (t) async {
    models
      ..onDevice = false
      ..hold = Completer<void>();
    server.searchResults = ['a3'];
    await open(t);
    await openSearch(t);
    await type(t, 'cat');

    expect(find.textContaining('288 MB'), findsOneWidget);
    expect(models.loads, 0);
    expect(server.searches, isEmpty);

    await t.tap(find.widgetWithText(FilledButton, 'Download'));
    await settle(t);
    expect(find.text('Downloading: 144 of 288 MB'), findsOneWidget);

    models.hold!.complete();
    await settle(t);
    expect(shown(t), ['a3'], reason: 'the search that was typed then runs');
  });

  testWidgets('off Wi-Fi the download waits; it is offered on Wi-Fi', (
    t,
  ) async {
    models.onDevice = false;
    final container = await open(t, onWifi: false);
    await openSearch(t);
    await type(t, 'cat');

    expect(find.text('Connect to Wi-Fi to download it.'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Download'))
          .onPressed,
      isNull,
    );

    (container.read(networkControllerProvider.notifier) as FakeNetwork).set(
      true,
    );
    await settle(t);

    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Download'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('a failed download says so and can be tried again', (t) async {
    models
      ..onDevice = false
      ..failure = ModelDownloadFailed(ModelCatalog.text, 503);
    server.searchResults = ['a0'];
    await open(t);
    await openSearch(t);
    await type(t, 'cat');
    await t.tap(find.widgetWithText(FilledButton, 'Download'));
    await settle(t);

    expect(
      find.text('The search model could not be downloaded. Try again.'),
      findsOneWidget,
    );

    models.failure = null;
    await t.tap(find.widgetWithText(FilledButton, 'Try again'));
    await settle(t);
    expect(shown(t), ['a0']);
  });

  testWidgets('leaving the screen frees the model', (t) async {
    server.searchResults = ['a0'];
    await open(t);
    await openSearch(t);
    await type(t, 'cat');
    expect(models.embedder.closed, isFalse);

    await t.pageBack();
    await settle(t);

    expect(models.embedder.closed, isTrue);
  });

  testWidgets('where the models cannot run there is no search icon', (t) async {
    await open(t, supported: false);

    expect(find.text('Describe a photo'), findsNothing);
  });

  test('megabytes are whole numbers for the prompt', () {
    expect(searchMegabytes(287679278), 288);
  });
}
