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
  bool isNenapu;
  String email;
  String password;

  /// When set, every authenticated request is answered with 401.
  bool sessionExpired = false;

  final requests = <http.Request>[];

  static const token = 'header.eyJleHAiOjQxMDI0NDQ4MDB9.sig';
  static const userId = 'user123456789ab';

  http.Client client() => MockClient(_handle);

  Future<http.Response> _handle(http.Request request) async {
    requests.add(request);
    if (!reachable) throw const SocketException('Connection refused');

    final path = request.url.path;
    final authed = request.headers['Authorization'] == token;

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
    return _json(404, {'status': 404, 'message': 'Not found.'});
  }

  http.Response _json(int status, Map<String, dynamic> body) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );
}
