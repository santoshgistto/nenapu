import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/backup/repair_server.dart';
import 'package:nenapu_media/nenapu_media.dart';
import 'package:pocketbase/pocketbase.dart';

void main() {
  late File original;
  String? token;
  late List<(String method, String path, String body)> requests;

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('nenapu-repair');
    addTearDown(() => dir.delete(recursive: true));
    original = File('${dir.path}/pm_1_o_a.jpg')..writeAsStringSync('whole');
    requests = [];
  });

  HttpRepairServer server(http.Response Function() answer) => HttpRepairServer(
    NenapuClient(
      'http://192.168.1.20:8090',
      authStore: AuthStore()
        ..save('session-token', RecordModel.fromJson({'id': 'user1'})),
      httpClientFactory: () => MockClient.streaming((request, body) async {
        token = request.headers['Authorization'];
        final sent = latin1.decode(await body.toBytes());
        requests.add((request.method, request.url.path, sent));
        final response = answer();
        return http.StreamedResponse(
          Stream.value(response.bodyBytes),
          response.statusCode,
          headers: response.headers,
        );
      }),
    ),
  );

  http.Response json(int status, Object body) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  test('looks up what is stored', () async {
    final found = await server(
      () => json(200, {
        'exists': true,
        'id': 'r1',
        'trashed': false,
        'preview': true,
        'sha256': 'b' * 64,
        'taken_at': '2022-03-19 06:30:00.000Z',
        'taken_from': 'name',
        'lat': 12.5,
        'lon': 77,
      }),
    ).look('a' * 64);
    expect(found.id, 'r1');
    expect(found.sha256, 'b' * 64);
    expect(found.preview, isTrue);
    expect(found.takenAt, DateTime.utc(2022, 3, 19, 6, 30));
    expect(found.takenFrom, TakenFrom.name);
    expect((found.lat, found.lon), (12.5, 77.0));
    expect(found.knowsDetails, isTrue);

    final older = await server(
      () => json(200, {'exists': true, 'id': 'r1', 'trashed': false}),
    ).look('a' * 64);
    expect(older.knowsDetails, isFalse);
  });

  test('corrects only what is given', () async {
    final s = server(() => json(200, {'id': 'r1'}));
    await s.correct(
      'r1',
      takenAt: DateTime.utc(2022, 3, 19, 6, 30),
      takenFrom: TakenFrom.name,
      place: (lat: 12.5, lon: 77.5),
    );
    await s.correct('r1', takenFrom: TakenFrom.camera);
    expect(requests.map((r) => (r.$1, r.$2)).toSet(), {
      ('PATCH', '/api/collections/assets/records/r1'),
    });
    expect(jsonDecode(requests[0].$3), {
      'taken_at': '2022-03-19 06:30:00.000Z',
      'taken_from': 'name',
      'lat': 12.5,
      'lon': 77.5,
    });
    expect(jsonDecode(requests[1].$3), {'taken_from': 'camera'});
  });

  test('adds a preview as a JPEG', () async {
    await server(() => json(200, {'id': 'r1'})).addPreview('r1', [1, 2]);
    expect(requests.single.$1, 'PATCH');
    expect(
      requests.single.$3,
      contains('name="preview"; filename="preview.jpg"'),
    );
    expect(requests.single.$3, contains('content-type: image/jpeg'));
  });

  test('sends the whole file', () async {
    final replaced = await server(() => json(200, {'replaced': true}))
        .complete('r1', 'c' * 64, original);
    expect(replaced, isTrue);
    expect(token, 'session-token');
    final (method, path, body) = requests.single;
    expect((method, path), ('POST', '/api/nenapu/assets/r1/original'));
    expect(body, contains('name="sha256"\r\n\r\n${'c' * 64}'));
    expect(body, contains('name="original"; filename="pm_1_o_a.jpg"'));
    expect(body, contains('whole'));
  });

  test('tells a refusal from a failure', () async {
    for (final status in [409, 404, 413]) {
      final s = server(() => json(status, {'replaced': false}));
      expect(await s.complete('r1', 'c' * 64, original), isFalse);
    }
    for (final (status, matcher) in [
      (401, isA<Unauthorized>()),
      (400, isA<ClientException>()),
      (500, isA<ClientException>()),
    ]) {
      final s = server(() => json(status, {}));
      await expectLater(s.complete('r1', 'c' * 64, original), throwsA(matcher));
    }
    final away = server(() => throw const SocketException('gone'));
    await expectLater(
      away.complete('r1', 'c' * 64, original),
      throwsA(isA<FileNotSent>()),
    );
    await expectLater(away.look('a' * 64), throwsA(isA<ServerAway>()));
  });
}
