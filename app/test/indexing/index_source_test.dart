import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/indexing/index_source.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:pocketbase/pocketbase.dart';

import '../backup/backup_fakes.dart';
import '../fake_server.dart';
import 'indexing_fakes.dart';

void main() {
  late FakeLibrary library;
  late MemoryBackupStore store;
  late FakeServer server;
  var onWifi = true;

  IndexSource source() => DefaultIndexSource(
    client: clientFor(server),
    backupStore: store,
    library: library,
    mayDownload: () => onWifi,
  );

  /// An asset on the server; [preview] empty means none was uploaded.
  Asset remote(String id, {String preview = 'preview_abc.jpg'}) {
    final json = FakeServer.assetJson(id, preview: preview);
    server.assets.add(json);
    return Asset.fromRecord(RecordModel.fromJson(json));
  }

  /// Marks [asset] as backed up from this phone's item [localId].
  Future<void> onPhone(Asset asset, String localId) async {
    library.add(localId);
    await store.addPending([localId]);
    await store.update(
      (await store.get(localId))!
          .copyWith(sha256: asset.sha256, state: BackupState.done),
    );
  }

  setUp(() {
    library = FakeLibrary();
    store = MemoryBackupStore();
    server = FakeServer();
    onWifi = true;
  });

  test(
    'a photo on the phone is read from the gallery, not the server',
    () async {
      final asset = remote('a1');
      await onPhone(asset, 'local1');

      final bytes = await source().jpegFor(asset);

      expect(utf8.decode(bytes!), 'local:local1');
      expect(server.requests, isEmpty);
    },
  );

  test('a photo not on the phone uses the server copy at index size', () async {
    final asset = remote('a1');
    server.indexThumbs['a1'] = [9, 8, 7];

    expect(await source().jpegFor(asset), [9, 8, 7]);
    expect(library.renditionCalls, isEmpty);
    expect(server.indexThumbRequests, ['a1']);
  });

  test('a local read failure falls back to the server copy', () async {
    final asset = remote('a1');
    await onPhone(asset, 'local1');
    library.unreadable = true;
    server.indexThumbs['a1'] = [9, 8, 7];

    expect(await source().jpegFor(asset), [9, 8, 7]);
    expect(library.renditionCalls, ['local1']);
  });

  test(
    'a photo deleted from the phone falls back to the server copy',
    () async {
      final asset = remote('a1');
      await onPhone(asset, 'local1');
      library.entries.clear();
      server.indexThumbs['a1'] = [9, 8, 7];

      expect(await source().jpegFor(asset), [9, 8, 7]);
    },
  );

  test(
    'when downloads must wait, a photo needing the server copy waits',
    () async {
      final asset = remote('a1');
      server.indexThumbs['a1'] = [9, 8, 7];
      onWifi = false;

      await expectLater(
        source().jpegFor(asset),
        throwsA(isA<IndexSourceWaitingForWifi>()),
      );
      expect(server.requests, isEmpty);
    },
  );

  test(
    'when downloads must wait, a photo on the phone is still read',
    () async {
      final asset = remote('a1');
      await onPhone(asset, 'local1');
      onWifi = false;

      expect(utf8.decode((await source().jpegFor(asset))!), 'local:local1');
    },
  );

  test('no local copy and no preview on the server: no source', () async {
    final asset = remote('a1', preview: '');

    expect(await source().jpegFor(asset), isNull);
    expect(server.requests, isEmpty);
  });

  test('a preview the server cannot serve: no source', () async {
    final asset = remote('a1'); // no index thumb registered: 404

    expect(await source().jpegFor(asset), isNull);
  });

  test('a server that cannot be reached is an error, not a skip', () async {
    final asset = remote('a1');
    server.reachable = false;

    await expectLater(source().jpegFor(asset), throwsA(anything));
  });
}
