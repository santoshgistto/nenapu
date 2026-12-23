import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nenapu_ai/nenapu_ai.dart';

void main() {
  late Directory dir;
  final content = Uint8List.fromList(List.generate(5000, (i) => i % 251));
  final goodHash = sha256.convert(content).toString();

  ModelFile file({String? hash, int? bytes}) => ModelFile(
    name: 'model.onnx',
    url: Uri.parse('https://models.test/model.onnx'),
    sha256: hash ?? goodHash,
    bytes: bytes ?? content.length,
  );

  setUp(() => dir = Directory.systemTemp.createTempSync('model_store'));
  tearDown(() => dir.deleteSync(recursive: true));

  List<String> names() =>
      dir.listSync().map((e) => e.uri.pathSegments.last).toList()..sort();

  test('a good download ends up in place under its own name', () async {
    var requests = 0;
    final store = ModelStore(
      dir,
      MockClient((request) async {
        requests++;
        expect(request.url.toString(), 'https://models.test/model.onnx');
        return http.Response.bytes(content, 200);
      }),
    );
    expect(await store.has(file()), isFalse);

    final progress = <(int, int)>[];
    final got = await store.ensure(
      file(),
      onProgress: (received, total) => progress.add((received, total)),
    );

    expect(got.path, '${dir.path}/model.onnx');
    expect(got.readAsBytesSync(), content);
    expect(await store.has(file()), isTrue);
    expect(names(), ['model.onnx']);
    expect(requests, 1);
    expect(progress.last, (content.length, content.length));
  });

  test('an existing good file is not downloaded again', () async {
    var requests = 0;
    final store = ModelStore(
      dir,
      MockClient((request) async {
        requests++;
        return http.Response.bytes(content, 200);
      }),
    );
    await store.ensure(file());
    await store.ensure(file());
    expect(requests, 1);
  });

  test('a wrong hash is deleted and reported', () async {
    final store = ModelStore(
      dir,
      MockClient((request) async => http.Response.bytes(content, 200)),
    );
    await expectLater(
      store.ensure(file(hash: 'f' * 64)),
      throwsA(isA<ModelCheckFailed>()),
    );
    expect(names(), isEmpty);
    expect(await store.has(file(hash: 'f' * 64)), isFalse);
  });

  test('an interrupted download leaves nothing at the final name', () async {
    final store = ModelStore(
      dir,
      MockClient.streaming((request, body) async {
        Stream<List<int>> cut() async* {
          yield content.sublist(0, 1000);
          throw const SocketException('cut');
        }

        return http.StreamedResponse(cut(), 200, contentLength: content.length);
      }),
    );
    await expectLater(store.ensure(file()), throwsA(isA<SocketException>()));
    expect(names(), isEmpty);
  });

  test('a server error is reported with its status', () async {
    final store = ModelStore(
      dir,
      MockClient((request) async => http.Response('gone', 404)),
    );
    await expectLater(
      store.ensure(file()),
      throwsA(
        isA<ModelDownloadFailed>().having((e) => e.status, 'status', 404),
      ),
    );
    expect(names(), isEmpty);
  });

  test('a leftover partial file is replaced, not appended to', () async {
    File('${dir.path}/model.onnx.part').writeAsBytesSync([9, 9, 9]);
    final store = ModelStore(
      dir,
      MockClient((request) async => http.Response.bytes(content, 200)),
    );
    await store.ensure(file());
    expect(File('${dir.path}/model.onnx').readAsBytesSync(), content);
    expect(names(), ['model.onnx']);
  });

  test('two requests for the same file download it once', () async {
    var requests = 0;
    final gate = Completer<void>();
    final store = ModelStore(
      dir,
      MockClient.streaming((request, body) async {
        requests++;
        final stream = Stream<List<int>>.fromFuture(
          gate.future.then((_) => content),
        );
        return http.StreamedResponse(
          stream,
          200,
          contentLength: content.length,
        );
      }),
    );
    final a = store.ensure(file());
    final b = store.ensure(file());
    gate.complete();
    final files = await Future.wait([a, b]);
    expect(requests, 1);
    expect(files[0].path, files[1].path);
  });

  test('a failed download can be tried again', () async {
    var fail = true;
    final store = ModelStore(
      dir,
      MockClient((request) async {
        if (fail) return http.Response('gone', 500);
        return http.Response.bytes(content, 200);
      }),
    );
    await expectLater(
      store.ensure(file()),
      throwsA(isA<ModelDownloadFailed>()),
    );
    fail = false;
    await store.ensure(file());
    expect(await store.has(file()), isTrue);
  });

  test('catalog files point at the pinned revision', () {
    for (final f in [
      ModelCatalog.image,
      ModelCatalog.imageFull,
      ModelCatalog.text,
      ModelCatalog.tokenizer,
    ]) {
      expect(
        f.url.toString(),
        startsWith(
          'https://huggingface.co/onnx-community/siglip2-base-patch16-224-ONNX/resolve/dedd1e35000301332db9d8d769b3c0f9d5af72ad/',
        ),
      );
      expect(f.sha256, hasLength(64));
    }
    expect(ModelCatalog.image.bytes, 186039516);
    expect(ModelCatalog.imageFull.bytes, 371807752);
    expect(ModelCatalog.text.bytes, 283438275);
    expect(ModelCatalog.tokenizer.bytes, 4241003);
    expect(ModelCatalog.modelId, 'siglip2-base-p16-224-v1');
  });
}
