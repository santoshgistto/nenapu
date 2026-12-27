import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import 'server_account.dart';

/// A server's name and accounts, and how much room its disk has, in bytes;
/// null when it cannot tell.
typedef ServerAccounts = ({
  String serverName,
  int? free,
  int? size,
  List<ServerAccount> accounts,
});

/// Manages a server's accounts, for its admins. Everything here throws an
/// [AccountFailure] when the server refuses.
class AccountsRepository {
  const AccountsRepository(this._client);

  final NenapuClient _client;

  Future<ServerAccounts> load() async {
    final list = await _send('users');
    final server = await _guarded(
      () => _client.pb.send<Map<String, dynamic>>('/api/nenapu/setup'),
    );
    return (
      serverName: server['name'] as String,
      free: list['free'] as int?,
      size: list['size'] as int?,
      accounts: [
        for (final item in list['items'] as List)
          ServerAccount.fromJson(item as Map<String, dynamic>),
      ],
    );
  }

  /// Returns the temporary password, which is not shown again.
  Future<String> add({required String name, required String email}) async {
    final answer = await _send(
      'users',
      method: 'POST',
      body: {'name': name.trim(), 'email': email.trim()},
    );
    return answer['password'] as String;
  }

  Future<void> setAdmin(String id, bool admin) =>
      _send('users/$id', method: 'PATCH', body: {'admin': admin});

  Future<void> setDisabled(String id, bool disabled) =>
      _send('users/$id', method: 'PATCH', body: {'disabled': disabled});

  /// Returns the temporary password.
  Future<String> resetPassword(String id) async {
    final answer = await _send('users/$id/reset-password', method: 'POST');
    return answer['password'] as String;
  }

  /// Deletes an account that is turned off, with all its photos.
  Future<void> remove(String id, {required String email}) => _guarded(
    () => _client.pb.send<dynamic>(
      '$_base/users/$id',
      method: 'DELETE',
      body: {'email': email.trim()},
    ),
  );

  Future<void> renameServer(String name) =>
      _send('server', method: 'PATCH', body: {'name': name.trim()});

  static const _base = '/api/nenapu/admin';

  Future<Map<String, dynamic>> _send(
    String path, {
    String method = 'GET',
    Map<String, dynamic> body = const {},
  }) => _guarded(
    () => _client.pb.send<Map<String, dynamic>>(
      '$_base/$path',
      method: method,
      body: body,
    ),
  );

  Future<T> _guarded<T>(Future<T> Function() request) async {
    try {
      return await _client.guard(request);
    } on ClientException catch (e) {
      throw AccountFailure.from(e);
    }
  }
}

final accountsRepositoryProvider = Provider<AccountsRepository>(
  (ref) => AccountsRepository(ref.watch(nenapuClientProvider)!),
);

/// The server's name and accounts. Asked again each time the screen is
/// opened.
final serverAccountsProvider = FutureProvider.autoDispose<ServerAccounts>(
  (ref) => ref.watch(accountsRepositoryProvider).load(),
  retry: (_, _) => null,
);
