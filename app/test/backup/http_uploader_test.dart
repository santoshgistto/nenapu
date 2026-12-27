import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/backup/http_uploader.dart';
import 'package:nenapu/src/backup/uploader.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:nenapu_media/nenapu_media.dart' show TakenFrom;
import 'package:pocketbase/pocketbase.dart';

void main() {
  late Directory dir;
  late File original;
  http.BaseRequest? sent;
  String sentBody = '';

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('nenapu-upload');
    original = File('${dir.path}/IMG_0042.HEIC')
      ..writeAsStringSync('the original bytes');
    sent = null;
    sentBody = '';
  });
  tearDown(() => dir.delete(recursive: true));

  HttpUploader uploader(Future<http.Response> Function() answer) {
    final client = NenapuClient(
      'http://192.168.1.20:8090',
      authStore: AuthStore()
        ..save('session-token', RecordModel.fromJson({'id': 'user1'})),
      httpClientFactory: () => MockClient.streaming((request, body) async {
        sent = request;
        // The body holds JPEG bytes, so it is not valid UTF-8.
        sentBody = latin1.decode(await body.toBytes());
        final response = await answer();
        return http.StreamedResponse(
          Stream.value(response.bodyBytes),
          response.statusCode,
          headers: response.headers,
        );
      }),
    );
    return HttpUploader(client);
  }

  UploadJob job({
    List<int>? preview = const [0xff, 0xd8, 0xff],
    DateTime? takenAt,
  }) => UploadJob(
    localId: 'local1',
    ownerId: 'user1',
    sha256: 'a' * 64,
    kind: AssetKind.video,
    takenAt: takenAt ?? DateTime.utc(2026, 12, 20, 10, 30),
    takenFrom: TakenFrom.file,
    width: 1920,
    height: 1080,
    duration: const Duration(milliseconds: 12500),
    lat: 12.9716,
    lon: 77.5946,
    original: original,
    preview: preview,
  );

  http.Response json(int status, Object body) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  test('sends everything the server needs, as the signed-in user', () async {
    final result = await uploader(() async => json(200, {'id': 'remote1'}))
        .upload(job());

    expect(result, isA<UploadCreated>());
    expect((result as UploadCreated).remoteId, 'remote1');
    expect(sent!.method, 'POST');
    expect(
      sent!.url.toString(),
      'http://192.168.1.20:8090/api/collections/assets/records',
    );
    expect(sent!.headers['Authorization'], 'session-token');

    String field(String name) =>
        RegExp('name="$name"\\r\\n\\r\\n([^\\r]*)\\r\\n')
            .firstMatch(sentBody)!
            .group(1)!;
    expect(field('owner'), 'user1');
    expect(field('sha256'), 'a' * 64);
    expect(field('kind'), 'video');
    expect(field('taken_at'), '2026-12-20 10:30:00.000Z');
    expect(field('taken_from'), 'file');
    expect(field('width'), '1920');
    expect(field('height'), '1080');
    expect(field('duration'), '12.5');
    expect(field('lat'), '12.9716');
    expect(field('lon'), '77.5946');
    expect(sentBody, contains('name="original"; filename="IMG_0042.HEIC"'));
    expect(sentBody, contains('the original bytes'));
    expect(sentBody, contains('name="preview"; filename="preview.jpg"'));
    expect(sentBody, contains('content-type: image/jpeg'));
  });

  test('leaves out what it does not know', () async {
    await uploader(() async => json(200, {'id': 'r'})).upload(
      UploadJob(
        localId: 'l',
        ownerId: 'user1',
        sha256: 'a' * 64,
        kind: AssetKind.photo,
        takenAt: null,
        width: 0,
        height: 0,
        duration: Duration.zero,
        lat: 0,
        lon: 0,
        original: original,
        preview: null,
      ),
    );

    expect(sentBody, isNot(contains('name="taken_at"')));
    expect(sentBody, isNot(contains('name="preview"')));
    expect(sentBody, isNot(contains('name="lat"')));
    expect(sentBody, contains('name="kind"'));
  });

  test('a taken_at in local time is sent as UTC', () async {
    final local = DateTime.utc(2026, 12, 20, 10, 30).toLocal();
    await uploader(() async => json(200, {'id': 'r'}))
        .upload(job(takenAt: local));
    expect(sentBody, contains('2026-12-20 10:30:00.000Z'));
  });

  test('400 because the file is already there is a duplicate', () async {
    final result = await uploader(
      () async => json(400, {
        'status': 400,
        'message': 'Failed to create record.',
        'data': {
          'sha256': {
            'code': 'validation_not_unique',
            'message': 'Value must be unique.',
          },
        },
      }),
    ).upload(job());
    expect(result, isA<UploadDuplicate>());
  });

  test('a file that changed meanwhile is tried again', () async {
    final result = await uploader(
      () async => json(400, {
        'data': {
          'sha256': {'code': 'validation_other_file', 'message': 'No.'},
        },
      }),
    ).upload(job());
    expect(result, isA<UploadRetryable>());
  });

  test('507 is a full server', () async {
    final result = await uploader(() async => json(507, {'status': 507}))
        .upload(job());
    expect(result, isA<UploadServerFull>());
  });

  test('any other 400 is rejected, with a reason', () async {
    final result = await uploader(
      () async => json(400, {
        'status': 400,
        'message': 'Failed to create record.',
        'data': {
          'original': {
            'code': 'validation_file_size_limit',
            'message': 'File too large.',
          },
        },
      }),
    ).upload(job());
    expect(result, isA<UploadRejected>());
    expect((result as UploadRejected).reason, contains('File too large.'));
  });

  test(
    'a malformed fingerprint is rejected, not mistaken for a duplicate',
    () async {
      final result = await uploader(
        () async => json(400, {
          'status': 400,
          'data': {
            'sha256': {
              'code': 'validation_match_invalid',
              'message': 'Invalid value format.',
            },
          },
        }),
      ).upload(job());
      expect(result, isA<UploadRejected>());
    },
  );

  test('401 is unauthorized', () async {
    final result = await uploader(() async => json(401, {'status': 401}))
        .upload(job());
    expect(result, isA<UploadUnauthorized>());
  });

  test('413 is rejected as too large', () async {
    final result = await uploader(() async => http.Response('', 413))
        .upload(job());
    expect(
      (result as UploadRejected).reason,
      'The server says this file is too large.',
    );
  });

  test('5xx is retryable', () async {
    for (final status in [500, 502, 503]) {
      final result = await uploader(() async => http.Response('oops', status))
          .upload(job());
      expect(result, isA<UploadRetryable>(), reason: '$status');
    }
  });

  test('a network failure is retryable', () async {
    final result = await uploader(
      () async => throw const SocketException('Connection reset'),
    ).upload(job());
    expect(result, isA<UploadRetryable>());
    expect((result as UploadRetryable).reason, "Couldn't reach the server.");
  });

  test('an original that vanished before sending is rejected', () async {
    original.deleteSync();
    final result = await uploader(() async => json(200, {'id': 'r'}))
        .upload(job());
    expect(result, isA<UploadRejected>());
  });

  group('with a stall limit', () {
    HttpUploader limited(
      Future<http.StreamedResponse> Function(http.ByteStream body) answer,
    ) => HttpUploader(
      NenapuClient(
        'http://192.168.1.20:8090',
        httpClientFactory: () =>
            MockClient.streaming((request, body) => answer(body)),
      ),
      stallLimit: const Duration(milliseconds: 200),
    );

    test('a server that stops answering can be tried again', () async {
      final result = await limited(
        (body) => Completer<http.StreamedResponse>().future,
      ).upload(job());
      expect(result, isA<UploadRetryable>());
    });

    test('an answer that stops half way can be tried again', () async {
      final result = await limited((body) async {
        await body.drain<void>();
        return http.StreamedResponse(StreamController<List<int>>().stream, 200);
      }).upload(job());
      expect(result, isA<UploadRetryable>());
    });

    test('a slow upload that keeps moving is not cut off', () async {
      // Sent in 64 KB pieces.
      original.writeAsBytesSync(List.filled(12 * 64 * 1024, 7));
      final watch = Stopwatch()..start();
      final result = await limited((body) async {
        await for (final _ in body) {
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"id":"new1"}')),
          200,
        );
      }).upload(job());
      expect(watch.elapsedMilliseconds, greaterThan(300));
      expect(result, isA<UploadCreated>());
    });
  });
}
