import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:pocketbase/pocketbase.dart';

import '../api/nenapu_client.dart';
import '../api/server_url.dart';
import 'session_store.dart';

/// Whether somebody is signed in to a Nenapu server.
sealed class AuthState {
  const AuthState();
}

class SignedOut extends AuthState {
  const SignedOut();
}

class SignedIn extends AuthState {
  const SignedIn({required this.userId, required this.serverUrl});

  final String userId;
  final String serverUrl;
}

/// The email or password was not accepted.
class InvalidCredentials implements Exception {
  const InvalidCredentials();
}

/// A saved session turned back into a signed-in client.
typedef RestoredSession = ({
  NenapuClient client,
  String userId,
  String serverUrl,
});

/// Rebuilds a client from what [AuthController] saved, or returns null
/// if [saved] cannot be read. Makes no network call.
RestoredSession? restoreSession(
  String saved, {
  http.Client Function()? httpClientFactory,
  void Function()? onUnauthorized,
}) {
  try {
    final data = jsonDecode(saved) as Map<String, dynamic>;
    final url = data['serverUrl'] as String;
    final record = RecordModel.fromJson(data['record'] as Map<String, dynamic>);
    final authStore = AuthStore()..save(data['token'] as String, record);
    return (
      client: NenapuClient(
        url,
        authStore: authStore,
        httpClientFactory: httpClientFactory,
        onUnauthorized: onUnauthorized,
      ),
      userId: record.id,
      serverUrl: url,
    );
  } on Object {
    return null;
  }
}

/// How HTTP clients are made. Overridden in tests.
final httpClientFactoryProvider = Provider<http.Client Function()?>(
  (ref) => null,
);

/// The client for the signed-in server, or null when signed out.
final nenapuClientProvider = Provider<NenapuClient?>((ref) {
  ref.watch(authControllerProvider);
  return ref.read(authControllerProvider.notifier).client;
});

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

/// Holds the session: signing in, signing out, and restoring a saved
/// session when the app starts.
class AuthController extends Notifier<AuthState> {
  NenapuClient? _client;

  /// The client for the signed-in server, or null when signed out.
  NenapuClient? get client => _client;

  @override
  AuthState build() => const SignedOut();

  /// Signs in to the server at [serverUrl].
  ///
  /// Throws a [ServerCheckFailure] when the address is unusable, and
  /// [InvalidCredentials] when the email or password is wrong.
  Future<void> signIn({
    required String serverUrl,
    required String email,
    required String password,
  }) async {
    // Find the first candidate address that is a Nenapu server. Only an
    // unreachable address moves on to the next one: an address that
    // answers but is not Nenapu is reported as such.
    final candidates = serverUrlCandidates(serverUrl);
    late String url;
    late NenapuClient client;
    for (final (index, candidate) in candidates.indexed) {
      url = candidate;
      client = _newClient(candidate, AuthStore());
      try {
        await client.checkServer();
        break;
      } on ServerCheckFailure catch (failure) {
        final isLast = index == candidates.length - 1;
        if (failure != ServerCheckFailure.unreachable || isLast) rethrow;
      }
    }

    final RecordAuth auth;
    try {
      auth = await client.pb
          .collection('users')
          .authWithPassword(email.trim(), password);
    } on ClientException catch (e) {
      if (e.statusCode == 0) throw ServerCheckFailure.unreachable;
      if (e.statusCode == 400 || e.statusCode == 401 || e.statusCode == 403) {
        throw const InvalidCredentials();
      }
      rethrow;
    }

    await ref
        .read(sessionStoreProvider)
        .write(
          jsonEncode({
            'serverUrl': url,
            'token': auth.token,
            'record': auth.record.toJson(),
          }),
        );
    _client = client;
    state = SignedIn(userId: auth.record.id, serverUrl: url);
  }

  /// Restores the saved session, if there is one. Makes no network
  /// call: a stale session is discovered by the first real request.
  Future<void> restore() async {
    final store = ref.read(sessionStoreProvider);
    final saved = await store.read();
    if (saved == null) return;

    final restored = restoreSession(
      saved,
      httpClientFactory: ref.read(httpClientFactoryProvider),
      onUnauthorized: () => unawaited(signOut()),
    );
    if (restored == null) {
      // Unreadable saved data is worthless; start signed out.
      await store.clear();
      return;
    }
    _client = restored.client;
    state = SignedIn(userId: restored.userId, serverUrl: restored.serverUrl);
  }

  Future<void> signOut() async {
    _client = null;
    state = const SignedOut();
    await ref.read(sessionStoreProvider).clear();
  }

  NenapuClient _newClient(String url, AuthStore authStore) => NenapuClient(
    url,
    authStore: authStore,
    httpClientFactory: ref.read(httpClientFactoryProvider),
    onUnauthorized: () => unawaited(signOut()),
  );
}
