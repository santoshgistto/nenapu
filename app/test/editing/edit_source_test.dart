import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/editing/edit_source.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:pocketbase/pocketbase.dart';

import '../backup/backup_fakes.dart';
import '../fake_server.dart';
import '../indexing/indexing_fakes.dart';

void main() {
  late FakeLibrary library;
  late MemoryBackupStore store;
  late FakeServer server;

  setUp(() {
    library = FakeLibrary();
    store = MemoryBackupStore();
    server = FakeServer();
  });

  /// An asset whose file has these [bytes].
  Asset asset(List<int> bytes) {
    final json = FakeServer.assetJson('a1')
      ..['sha256'] = sha256.convert(bytes).toString();
    server.assets.add(json);
    return Asset.fromRecord(RecordModel.fromJson(json));
  }

  Future<void> backedUpFrom(String localId, Asset asset) async {
    await store.addPending([localId]);
    await store.update(
      (await store.get(localId))!
          .copyWith(sha256: asset.sha256, state: BackupState.done),
    );
  }

  Future<EditSource> load(Asset asset) => loadEditSource(
    asset: asset,
    client: clientFor(server),
    store: store,
    library: library,
  );

  List<String> files() => [
    for (final r in server.requests)
      if (r.url.path.startsWith('/api/files/assets/')) r.url.toString(),
  ];

  test("uses the phone's own file when it is the same one", () async {
    final photo = asset(utf8.encode('bytes of local1'));
    library.add('local1');
    await backedUpFrom('local1', photo);

    final source = await load(photo);

    expect(utf8.decode(source.bytes), 'bytes of local1');
    expect(source.onThisPhone, isTrue);
    expect(server.requests, isEmpty);
  });

  test("uses the server's original when the phone's file changed", () async {
    final photo = asset(utf8.encode('as it was backed up'));
    library.add('local1');
    await backedUpFrom('local1', photo);

    final source = await load(photo);

    expect(source.bytes, server.fileBytes);
    expect(source.onThisPhone, isFalse);
  });

  test("uses the server's original when the photo left the phone", () async {
    final photo = asset(utf8.encode('bytes of local1'));
    await backedUpFrom('local1', photo);

    final source = await load(photo);

    expect(source.bytes, server.fileBytes);
    expect(source.onThisPhone, isFalse);
  });

  test('downloads the original file, not the preview', () async {
    final source = await load(asset(utf8.encode('from another phone')));

    expect(source.onThisPhone, isFalse);
    expect(files().single, contains('/original_a1.jpg'));
    expect(files().single, isNot(contains('thumb')));
  });

  test('a file the server cannot give is an error', () async {
    final photo = asset(utf8.encode('x'));
    server.reachable = false;
    await expectLater(load(photo), throwsA(isA<Exception>()));
    expect(const FileUnavailable(404), isA<Exception>());
  });
}
