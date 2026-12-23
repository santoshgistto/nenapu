import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A scripted stand-in for a Nenapu server.
class FakeServer {
  FakeServer({
    this.reachable = true,
    this.isNenapu = true,
    this.email = 'a@example.com',
    this.password = 'correct-password',
  });

  bool reachable;

  /// When set, only requests with this scheme are answered; the other
  /// fails the way a TLS handshake against a plain-http server does.
  String? onlyScheme;
  bool isNenapu;
  String email;
  String password;

  /// When set, every authenticated request is answered with 401.
  bool sessionExpired = false;

  final requests = <http.Request>[];

  /// Asset records, as the server would return them, newest first.
  final assets = <Map<String, dynamic>>[];

  /// File tokens handed out so far; each new one is different.
  int tokensIssued = 0;

  /// Seconds a newly issued file token stays valid.
  int fileTokenLifetime = 180;

  /// The time file tokens are issued at. Tests move this forward.
  DateTime now = DateTime.utc(2026, 12, 22, 12);

  /// Bytes served for any file request with a current token.
  List<int> fileBytes = const [1, 2, 3];

  String? _currentFileToken;

  static Map<String, dynamic> assetJson(
    String id, {
    String kind = 'photo',
    String takenAt = '2026-12-20 10:30:00.000Z',
    String created = '2026-12-21 08:00:00.000Z',
    String preview = 'preview_abc.jpg',
    int width = 4000,
    int height = 3000,
    double duration = 0,
    double lat = 0,
    double lon = 0,
  }) => {
    'id': id,
    'collectionId': 'pbc_assets',
    'collectionName': 'assets',
    'owner': userId,
    'sha256': id.padRight(64, '0'),
    'kind': kind,
    'taken_at': takenAt,
    'width': width,
    'height': height,
    'duration': duration,
    'lat': lat,
    'lon': lon,
    'original': 'original_$id.jpg',
    'preview': preview,
    'index_state': 'pending',
    'created': created,
    'updated': created,
  };

  static const token = 'header.eyJleHAiOjQxMDI0NDQ4MDB9.sig';
  static const userId = 'user123456789ab';

  http.Client client() => MockClient(_handle);

  Future<http.Response> _handle(http.Request request) async {
    requests.add(request);
    if (!reachable) throw const SocketException('Connection refused');
    if (onlyScheme != null && request.url.scheme != onlyScheme) {
      throw const HandshakeException('wrong version number');
    }

    final path = request.url.path;
    final authed = request.headers['Authorization'] == token;

    if (path.startsWith('/api/files/assets/')) {
      final token = request.url.queryParameters['token'];
      if (token == null || token != _currentFileToken) {
        return _json(404, {'status': 404, 'message': 'Not found.'});
      }
      return http.Response.bytes(fileBytes, 200);
    }
    if (path == '/api/health') {
      return _json(200, {'code': 200, 'message': 'API is healthy.'});
    }
    if (!isNenapu) return _json(404, {'status': 404, 'message': 'Not found.'});

    if (path == '/api/collections/users/auth-with-password') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (body['identity'] == email && body['password'] == password) {
        return _json(200, {
          'token': token,
          'record': {'id': userId, 'collectionName': 'users', 'email': email},
        });
      }
      return _json(400, {'status': 400, 'message': 'Failed to authenticate.'});
    }
    if (!authed || sessionExpired) {
      return _json(401, {'status': 401, 'message': 'Unauthorized.'});
    }
    if (path == '/api/nenapu/assets/exists') {
      return _json(200, {'exists': false, 'id': ''});
    }
    if (path == '/api/files/token') {
      tokensIssued++;
      final exp =
          now
              .add(Duration(seconds: fileTokenLifetime))
              .millisecondsSinceEpoch ~/
          1000;
      final payload = base64Url
          .encode(utf8.encode(jsonEncode({'exp': exp, 'n': tokensIssued})))
          .replaceAll('=', '');
      _currentFileToken = 'h.$payload.s';
      return _json(200, {'token': _currentFileToken});
    }
    if (path == '/api/collections/assets/records' && request.method == 'GET') {
      final page = int.parse(request.url.queryParameters['page'] ?? '1');
      final perPage = int.parse(request.url.queryParameters['perPage'] ?? '30');
      final start = (page - 1) * perPage;
      final items = assets.skip(start).take(perPage).toList();
      return _json(200, {
        'page': page,
        'perPage': perPage,
        'totalItems': assets.length,
        'totalPages': (assets.length / perPage).ceil(),
        'items': items,
      });
    }
    const recordPrefix = '/api/collections/assets/records/';
    if (path.startsWith(recordPrefix)) {
      final id = path.substring(recordPrefix.length);
      final index = assets.indexWhere((a) => a['id'] == id);
      if (index < 0) {
        return _json(404, {'status': 404, 'message': 'Not found.'});
      }
      if (request.method == 'DELETE') {
        assets.removeAt(index);
        return http.Response('', 204);
      }
      return _json(200, assets[index]);
    }
    return _json(404, {'status': 404, 'message': 'Not found.'});
  }

  http.Response _json(int status, Map<String, dynamic> body) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );
}
