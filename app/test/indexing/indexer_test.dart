import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/indexing/index_source.dart';
import 'package:nenapu/src/indexing/indexer.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:nenapu_ai/nenapu_ai.dart';

import '../fake_server.dart';
import 'indexing_fakes.dart';

/// Hands out pictures by asset id, as the tests arrange.
class FakeSource implements IndexSource {
  /// Asset ids with no readable picture anywhere.
  final missing = <String>{};

  /// Asset ids whose picture must come from the server over Wi-Fi.
  final needsWifi = <String>{};

  /// Asset ids whose bytes are not a picture.
  final broken = <String>{};

  bool onWifi = true;
  Object? failure;
  final asked = <String>[];

  @override
  Future<Uint8List?> jpegFor(Asset asset) async {
    asked.add(asset.id);
    if (failure != null) throw failure!;
    if (missing.contains(asset.id)) return null;
    if (needsWifi.contains(asset.id) && !onWifi) {
      throw const IndexSourceWaitingForWifi();
    }
    return Uint8List.fromList(
      utf8.encode(broken.contains(asset.id) ? 'broken' : 'picture'),
    );
  }
}

void main() {
  late FakeServer server;
  late FakeSource source;
  late FakeEmbedder embedder;

  Indexer indexer({int pageSize = 200}) => Indexer(
    client: clientFor(server),
    ownerId: FakeServer.userId,
    source: source,
    embedder: embedder,
    prepare: fakePrepare,
    pageSize: pageSize,
  );

  void seed(int count) {
    for (var i = 0; i < count; i++) {
      server.assets.add(FakeServer.assetJson('a$i'));
    }
  }

  List<String> states() => [
    for (final a in server.assets) a['index_state'] as String,
  ];

  setUp(() {
    server = FakeServer();
    source = FakeSource();
    embedder = FakeEmbedder();
  });

  test('every pending photo gets a vector and becomes indexed', () async {
    seed(3);
    server.assets[1]['index_state'] = 'done';

    final result = await indexer().run();

    expect(result.indexed, 2);
    expect(result.skipped, 0);
    expect(result.waiting, 0);
    expect(source.asked, ['a0', 'a2'], reason: 'done ones are left alone');
    expect(states(), ['done', 'done', 'done']);
    final stored = server.embeddings.first;
    expect(stored['asset'], 'a0');
    expect(stored['model_id'], ModelCatalog.modelId);
    expect(stored['vector'], encodeVector(Float32List(vectorLength)..[0] = 1));
  });

  test(
    'a photo with no readable picture is skipped and the run goes on',
    () async {
      seed(3);
      source.missing.add('a1');

      final result = await indexer().run();

      expect(result.indexed, 2);
      expect(result.skipped, 1);
      expect(states(), ['done', 'pending', 'done']);
    },
  );

  test('bytes that are not a picture are skipped', () async {
    seed(2);
    source.broken.add('a0');

    final result = await indexer().run();

    expect(result.indexed, 1);
    expect(result.skipped, 1);
    expect(embedder.images, 1);
  });

  test('a skipped photo is not tried again in the same session', () async {
    seed(2);
    source.missing.add('a0');
    final session = indexer();

    await session.run();
    source.asked.clear();
    final second = await session.run();

    expect(source.asked, isEmpty);
    expect(second.indexed, 0);
    expect(second.skipped, 1);
  });

  test('a vector another device already stored counts as done', () async {
    seed(1);
    server.embeddings.add({'asset': 'a0', 'model_id': ModelCatalog.modelId});

    final result = await indexer().run();

    expect(result.indexed, 1);
    expect(result.skipped, 0);
  });

  test('a vector the server refuses is skipped', () async {
    seed(2);
    server.rejectVectorFor.add('a0');

    final result = await indexer().run();

    expect(result.indexed, 1);
    expect(result.skipped, 1);
  });

  test(
    'without Wi-Fi, photos on the phone are indexed and the rest wait',
    () async {
      seed(3);
      source
        ..needsWifi.add('a1')
        ..onWifi = false;
      final session = indexer();

      final first = await session.run();

      expect(first.indexed, 2);
      expect(first.waiting, 1);
      expect(first.skipped, 0);
      expect(states(), ['done', 'pending', 'done']);

      source.onWifi = true;
      final second = await session.run();

      expect(second.indexed, 1, reason: 'waiting is not skipping');
      expect(second.waiting, 0);
      expect(states(), ['done', 'done', 'done']);
    },
  );

  test('works through more photos than fit in one page', () async {
    seed(7);
    source.missing.addAll({'a0', 'a3'});

    final result = await indexer(pageSize: 2).run();

    expect(result.indexed, 5);
    expect(result.skipped, 2);
    expect(source.asked.toSet().length, 7);
    expect(source.asked.length, 7, reason: 'nobody is asked twice');
  });

  test('a whole page of skipped photos does not stop the run', () async {
    seed(5);
    source.missing.addAll({'a0', 'a1', 'a2', 'a3'});

    final result = await indexer(pageSize: 2).run();

    expect(result.indexed, 1);
    expect(result.skipped, 4);
  });

  test('progress is reported after each photo', () async {
    seed(3);
    source.missing.add('a1');
    final seen = <String>[];

    await indexer().run(
      onProgress: (p) => seen.add('${p.indexed}/${p.skipped}/${p.waiting}'),
    );

    expect(seen, ['1/0/0', '1/1/0', '2/1/0']);
  });

  test('stop ends the run after the photo in hand', () async {
    seed(5);
    late Indexer session;
    session = indexer();

    final result = await session.run(
      onProgress: (p) {
        if (p.indexed == 2) session.stop();
      },
    );

    expect(result.indexed, 2);
    expect(states().where((s) => s == 'done').length, 2);
  });

  test('a server that cannot be reached ends the run with an error', () async {
    seed(2);
    server.reachable = false;

    await expectLater(indexer().run(), throwsA(anything));
  });

  test('an ended session ends the run as Unauthorized', () async {
    seed(2);
    server.sessionExpired = true;

    await expectLater(indexer().run(), throwsA(isA<Unauthorized>()));
  });

  test(
    'a failure reading pictures ends the run instead of skipping all',
    () async {
      seed(2);
      source.failure = StateError('offline');

      await expectLater(indexer().run(), throwsA(isA<StateError>()));
      expect(states(), ['pending', 'pending']);
    },
  );

  test('nothing pending: nothing happens', () async {
    final result = await indexer().run();

    expect(result.indexed, 0);
    expect(embedder.images, 0);
  });
}
