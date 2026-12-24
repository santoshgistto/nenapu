import 'package:pocketbase/pocketbase.dart';

import '../api/nenapu_client.dart';
import '../api/server_url.dart';

/// Why a server could not be set up.
enum SetupFailure implements Exception {
  wrongCode,
  tooManyTries,
  alreadySetUp,

  /// The server did not accept what was typed.
  invalid,

  /// Something else went wrong.
  failed,
}

/// What a new server is set up with.
class NewServer {
  const NewServer({
    required this.code,
    required this.serverName,
    required this.name,
    required this.email,
    required this.password,
  });

  final String code;
  final String serverName;
  final String name;
  final String email;
  final String password;
}

const _path = '/api/nenapu/setup';

/// Whether nobody has set up this server yet. An older server does not
/// know the question and answers with a page, which means no.
Future<bool> setupNeeded(NenapuClient client) async {
  try {
    final answer = await client.pb
        .send<dynamic>(_path)
        .timeout(const Duration(seconds: 8));
    return answer is Map && answer['needed'] == true;
  } on Object {
    return false;
  }
}

/// Makes the first account, an admin. Throws a [SetupFailure] or
/// [ServerCheckFailure.unreachable].
Future<RecordAuth> setUpServer(NenapuClient client, NewServer server) async {
  try {
    final answer = await client.pb.send<Map<String, dynamic>>(
      _path,
      method: 'POST',
      body: {
        'code': server.code.trim(),
        'server_name': server.serverName.trim(),
        'name': server.name.trim(),
        'email': server.email.trim(),
        'password': server.password,
      },
    );
    return RecordAuth.fromJson(answer);
  } on ClientException catch (e) {
    if (e.statusCode == 0) throw ServerCheckFailure.unreachable;
    throw switch (e.response['code']) {
      'wrong_code' => SetupFailure.wrongCode,
      'too_many_tries' => SetupFailure.tooManyTries,
      'already_set_up' => SetupFailure.alreadySetUp,
      'invalid' => SetupFailure.invalid,
      _ => SetupFailure.failed,
    };
  }
}
