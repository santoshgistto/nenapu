import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/app.dart';
import 'package:nenapu/src/auth/auth_controller.dart';
import 'package:nenapu/src/backup/backup_controller.dart';
import 'package:nenapu/src/library/asset_picture.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:nenapu/src/library/timeline.dart';
import 'package:nenapu/src/library/timeline_controller.dart';
import 'package:nenapu/src/router.dart';
import 'package:pocketbase/pocketbase.dart';

import 'package:nenapu_ui/nenapu_ui.dart';

import '../find_napi.dart';
import '../fake_server.dart';

Asset _asset(
  String id,
  String takenAt, {
  String kind = 'photo',
  double duration = 0,
  String created = '2026-12-21 08:00:00.000Z',
}) => Asset.fromRecord(
  RecordModel.fromJson(
    FakeServer.assetJson(
      id,
      takenAt: takenAt,
      created: created,
      kind: kind,
      duration: duration,
    ),
  ),
);

class _SignedIn extends AuthController {
  _SignedIn(this.server);

  final FakeServer server;

  @override
  AuthState build() => const SignedIn(
    userId: FakeServer.userId,
    serverUrl: 'https://photos.example.com',
  );

  @override
  NenapuClient get client => _client ??= NenapuClient(
    'https://photos.example.com',
    authStore: AuthStore()
      ..save(FakeServer.token, RecordModel.fromJson({'id': FakeServer.userId})),
    httpClientFactory: server.client,
  );
  NenapuClient? _client;
}

ProviderContainer _container(FakeServer server) {
  final container = ProviderContainer(
    overrides: [
      authControllerProvider.overrideWith(() => _SignedIn(server)),
      backupSupportedProvider.overrideWithValue(true),
      assetImageBuilderProvider.overrideWithValue(
        (client, asset, size, token) => AssetImageProvider(client, asset, size),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<ProviderContainer> _pumpApp(WidgetTester t, FakeServer server) async {
  final container = _container(server);
  await t.pumpWidget(
    UncontrolledProviderScope(container: container, child: const NenapuApp()),
  );
  await t.pumpAndSettle();
  return container;
}

void main() {
  group('insert', () {
    Future<TimelineController> loaded(ProviderContainer container) async {
      await container.read(timelineControllerProvider.future);
      return container.read(timelineControllerProvider.notifier);
    }

    List<String> ids(ProviderContainer container) => [
      for (final a
          in container.read(timelineControllerProvider).requireValue.assets)
        a.id,
    ];

    FakeServer server({int count = 3}) => FakeServer()
      ..assets.addAll([
        for (var i = 0; i < count; i++)
          FakeServer.assetJson(
            'p$i',
            takenAt: DateTime.utc(
              2026,
              12,
              20,
            ).subtract(Duration(hours: i)).toIso8601String(),
          ),
      ]);

    test('puts an edited copy directly before its original', () async {
      final container = _container(server());
      final timeline = await loaded(container);
      timeline.insert(
        _asset(
          'edit',
          DateTime.utc(2026, 12, 19, 23).toIso8601String(),
          created: '2026-12-23 08:00:00.000Z',
        ),
      );
      expect(ids(container), ['p0', 'edit', 'p1', 'p2']);
    });

    test(
      'adds the oldest photo at the end when everything is loaded',
      () async {
        final container = _container(server());
        (await loaded(container)).insert(_asset('old', '2001-01-01 00:00:00Z'));
        expect(ids(container).last, 'old');
      },
    );

    test('leaves out a photo that a later page will bring', () async {
      final container = _container(server(count: 201));
      (await loaded(container)).insert(_asset('old', '2001-01-01 00:00:00Z'));
      expect(ids(container), isNot(contains('old')));
    });

    test('the next page brings nothing twice', () async {
      final fake = server(count: 201);
      final container = _container(fake);
      final timeline = await loaded(container);
      final edit = FakeServer.assetJson(
        'edit',
        takenAt: DateTime.utc(2026, 12, 20).toIso8601String(),
        created: '2026-12-23 08:00:00.000Z',
      );
      fake.assets.insert(0, edit);
      timeline.insert(Asset.fromRecord(RecordModel.fromJson(edit)));
      await timeline.loadMore();

      expect(ids(container), hasLength(202));
      expect(ids(container).toSet(), hasLength(202));
    });
  });

  group('groupByDay', () {
    DateTime same(DateTime d) => d;

    test('photos of the same moment: the latest upload comes first', () {
      // Enough of them that an unstable sort would mix them up.
      final assets = [
        for (var i = 0; i < 60; i++)
          _asset(
            'a$i',
            '2026-12-20 09:00:00.000Z',
            created: DateTime.utc(2026, 12, 21, 0, i).toIso8601String(),
          ),
      ]..shuffle();
      final section = groupByDay(assets, toLocal: same).single;
      expect(section.assets.map((a) => a.id), [
        for (var i = 59; i >= 0; i--) 'a$i',
      ]);
    });

    test(
      'groups by day, newest day first, newest asset first within a day',
      () {
        final sections = groupByDay([
          _asset('c', '2026-12-20 09:00:00.000Z'),
          _asset('a', '2026-12-22 18:00:00.000Z'),
          _asset('d', '2026-12-20 07:00:00.000Z'),
          _asset('b', '2026-12-22 08:00:00.000Z'),
        ], toLocal: same);

        expect(sections.map((s) => s.day), [
          DateTime.utc(2026, 12, 22),
          DateTime.utc(2026, 12, 20),
        ]);
        expect(sections[0].assets.map((a) => a.id), ['a', 'b']);
        expect(sections[1].assets.map((a) => a.id), ['c', 'd']);
      },
    );

    test('the day is the local calendar day, not the UTC one', () {
      // 23:30 UTC on the 21st is already the 22nd five and a half hours east.
      DateTime india(DateTime d) =>
          d.add(const Duration(hours: 5, minutes: 30));
      final sections = groupByDay([
        _asset('a', '2026-12-21 23:30:00.000Z'),
      ], toLocal: india);
      expect(sections.single.day, DateTime.utc(2026, 12, 22));
    });

    test('an empty list gives no sections', () {
      expect(groupByDay(const [], toLocal: same), isEmpty);
    });
  });

  group('dayLabel', () {
    final today = DateTime(2026, 12, 22);

    test('today and yesterday are named', () {
      expect(dayLabel(DateTime(2026, 12, 22), today: today), 'Today');
      expect(dayLabel(DateTime(2026, 12, 21), today: today), 'Yesterday');
    });

    test('other days are written out', () {
      expect(
        dayLabel(DateTime(2026, 12, 20), today: today),
        '20 December 2026',
      );
      expect(dayLabel(DateTime(2025, 1, 5), today: today), '5 January 2025');
    });
  });

  test('formatDuration', () {
    expect(formatDuration(const Duration(seconds: 7)), '0:07');
    expect(formatDuration(const Duration(minutes: 3, seconds: 5)), '3:05');
    expect(
      formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
  });

  group('TimelineController', () {
    FakeServer serverWith(int count) => FakeServer()
      ..assets.addAll([
        for (var i = 0; i < count; i++)
          FakeServer.assetJson('a${i.toString().padLeft(3, '0')}'),
      ]);

    test('loads the first page', () async {
      final c = _container(serverWith(3));
      final state = await c.read(timelineControllerProvider.future);
      expect(state.assets, hasLength(3));
      expect(state.hasMore, isFalse);
    });

    test('loadMore appends the next page and stops at the end', () async {
      final server = serverWith(450);
      final c = _container(server);
      await c.read(timelineControllerProvider.future);
      final controller = c.read(timelineControllerProvider.notifier);

      await controller.loadMore();
      var state = c.read(timelineControllerProvider).requireValue;
      expect(state.assets, hasLength(400));
      expect(state.hasMore, isTrue);

      await controller.loadMore();
      state = c.read(timelineControllerProvider).requireValue;
      expect(state.assets, hasLength(450));
      expect(state.hasMore, isFalse);

      final before = server.requests.length;
      await controller.loadMore();
      expect(server.requests.length, before, reason: 'no request past the end');
    });

    test('overlapping loadMore calls fetch a page once', () async {
      final server = serverWith(450);
      final c = _container(server);
      await c.read(timelineControllerProvider.future);
      final controller = c.read(timelineControllerProvider.notifier);

      await Future.wait([controller.loadMore(), controller.loadMore()]);

      expect(
        c.read(timelineControllerProvider).requireValue.assets,
        hasLength(400),
      );
    });

    test('refresh replaces the list', () async {
      final server = serverWith(2);
      final c = _container(server);
      await c.read(timelineControllerProvider.future);

      server.assets.insert(0, FakeServer.assetJson('new'));
      await c.read(timelineControllerProvider.notifier).refresh();

      final state = c.read(timelineControllerProvider).requireValue;
      expect(state.assets.map((a) => a.id).first, 'new');
      expect(state.assets, hasLength(3));
    });
  });

  group('TimelineScreen', () {
    testWidgets('an empty library offers to set up backup', (t) async {
      final container = await _pumpApp(t, FakeServer());

      expect(find.text('No photos yet'), findsOneWidget);
      expect(find.byNapi(NapiPose.welcome), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, 'Set up backup'));
      await t.pumpAndSettle();
      expect(container.read(routerProvider).state.uri.path, Routes.backup);
    });

    testWidgets('a load error offers to try again, and recovers', (t) async {
      final server = FakeServer(reachable: false);
      await _pumpApp(t, server);
      expect(find.text("Couldn't load your photos"), findsOneWidget);

      server
        ..reachable = true
        ..assets.add(FakeServer.assetJson('a1'));
      await t.tap(find.widgetWithText(FilledButton, 'Try again'));
      await t.pumpAndSettle();

      expect(find.text("Couldn't load your photos"), findsNothing);
      expect(find.byKey(const ValueKey('tile-a1')), findsOneWidget);
    });

    testWidgets('shows day headers and a tile per asset', (t) async {
      final server = FakeServer()
        ..assets.addAll([
          FakeServer.assetJson('a1', takenAt: '2024-03-02 10:00:00.000Z'),
          FakeServer.assetJson('a2', takenAt: '2024-03-02 09:00:00.000Z'),
          FakeServer.assetJson('a3', takenAt: '2023-07-15 09:00:00.000Z'),
        ]);
      await _pumpApp(t, server);

      expect(find.text('2 March 2024'), findsOneWidget);
      // Shares the row, above its one photo.
      expect(find.text('15 Jul 2023'), findsOneWidget);
      for (final id in ['a1', 'a2', 'a3']) {
        expect(find.byKey(ValueKey('tile-$id')), findsOneWidget);
      }
    });

    testWidgets('tapping a tile opens the viewer route', (t) async {
      final server = FakeServer()..assets.add(FakeServer.assetJson('a1'));
      final container = await _pumpApp(t, server);

      await t.tap(find.byKey(const ValueKey('tile-a1')));
      await t.pumpAndSettle();

      expect(container.read(routerProvider).state.uri.path, Routes.asset('a1'));
    });

    testWidgets('video tiles show their duration, photos do not', (t) async {
      final server = FakeServer()
        ..assets.addAll([
          FakeServer.assetJson('v1', kind: 'video', duration: 75),
          FakeServer.assetJson('p1'),
        ]);
      await _pumpApp(t, server);

      expect(find.text('1:15'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('tile-p1')),
          matching: find.byIcon(Icons.play_arrow),
        ),
        findsNothing,
      );
    });

    testWidgets('three columns in portrait, five in landscape', (t) async {
      final server = FakeServer()
        ..assets.addAll([
          for (var i = 0; i < 6; i++) FakeServer.assetJson('a$i'),
        ]);
      addTearDown(t.view.reset);

      t.view
        ..physicalSize = const Size(400, 800)
        ..devicePixelRatio = 1;
      await _pumpApp(t, server);
      final portrait = t.getSize(find.byKey(const ValueKey('tile-a0'))).width;
      expect(portrait, closeTo(400 / 3, 2));

      t.view.physicalSize = const Size(800, 400);
      await t.pumpAndSettle();
      final landscape = t.getSize(find.byKey(const ValueKey('tile-a0'))).width;
      expect(landscape, closeTo((800 - 100 - 18 - 2 * 16 - 4 * 5) / 5, 2));
    });
  });
}
