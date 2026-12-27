import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:pocketbase/pocketbase.dart';

import '../api/nenapu_client.dart';
import '../api/server_url.dart';
import '../library/asset_picture.dart' show forgetImagesProvider;
import '../setup/setup_api.dart';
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

/// Signed in with a password that an admin gave out. Nothing opens
/// until the person has chosen their own.
class MustChoosePassword extends AuthState {
  const MustChoosePassword({
    required this.email,
    required this.serverUrl,
    required this.asksForTemporary,
  });

  final String email;
  final String serverUrl;

  /// Whether the temporary password has to be typed again, because the
  /// app was closed meanwhile. It is never stored.
  final bool asksForTemporary;
}

/// The account exists, but an admin has turned it off.
class AccountTurnedOff implements Exception {
  const AccountTurnedOff();
}

/// Nobody has set up the server at [serverUrl] yet.
class ServerNeedsSetup implements Exception {
  const ServerNeedsSetup(this.serverUrl);

  final String serverUrl;
}

/// The chosen password is the temporary one.
class SamePassword implements Exception {
  const SamePassword();
}

/// The password in use, or the temporary one, was typed wrong.
class WrongPassword implements Exception {
  const WrongPassword();
}

/// So many wrong passwords came from here that the server waits.
class TooManyTries implements Exception {
  const TooManyTries();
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
  bool mustChoosePassword,
});

/// Rebuilds a client from what [AuthController] saved, or returns null
/// if [saved] cannot be read. Makes no network call.
///
/// A session opened with a temporary password is good for nothing but
/// choosing another, so it counts only when [evenTemporary] is set.
RestoredSession? restoreSession(
  String saved, {
  http.Client Function()? httpClientFactory,
  void Function()? onUnauthorized,
  bool evenTemporary = false,
}) {
  try {
    final data = jsonDecode(saved) as Map<String, dynamic>;
    final url = data['serverUrl'] as String;
    final record = RecordModel.fromJson(data['record'] as Map<String, dynamic>);
    final mustChoose = record.getBoolValue(_mustChange);
    if (mustChoose && !evenTemporary) return null;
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
      mustChoosePassword: mustChoose,
    );
  } on Object {
    return null;
  }
}

/// Renews the session in [saved] through [client] and puts it back into
/// [store]. Returns whether the server answered; throws [Unauthorized] when
/// the session is over.
///
/// For the background, where there is no [AuthController]: sessions end
/// unless they are renewed, also for somebody who never opens the app.
Future<bool> renewSession(
  SessionStore store,
  String saved,
  RestoredSession session,
) async {
  final RecordAuth auth;
  try {
    auth = await session.client.guard(
      () => session.client.pb.collection('users').authRefresh(),
    );
  } on ClientException {
    return false;
  }
  // Somebody may have signed out, or in as somebody else, meanwhile.
  if (await store.read() == saved) {
    await store.write(encodeSession(session.serverUrl, auth));
  }
  return true;
}

/// The form in which a session is kept.
String encodeSession(String url, RecordAuth auth) => jsonEncode({
  'serverUrl': url,
  'token': auth.token,
  'record': auth.record.toJson(),
});

const _mustChange = 'must_change_password';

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

  /// Of a session that still needs a password; see [MustChoosePassword].
  NenapuClient? _limited;
  String? _temporary;

  bool _renewing = false;

  /// The client for the signed-in server, or null when signed out.
  NenapuClient? get client => _client;

  @override
  AuthState build() => const SignedOut();

  /// Signs in to the server at [serverUrl].
  ///
  /// Throws a [ServerCheckFailure] when the address is unusable, and
  /// [InvalidCredentials] when the email or password is wrong,
  /// [AccountTurnedOff], or [ServerNeedsSetup].
  Future<void> signIn({
    required String serverUrl,
    required String email,
    required String password,
  }) async {
    final (:url, :client) = await _connect(serverUrl);

    final RecordAuth auth;
    try {
      auth = await client.pb
          .collection('users')
          .authWithPassword(email.trim(), password);
    } on ClientException catch (e) {
      if (e.statusCode == 0) throw ServerCheckFailure.unreachable;
      if (e.statusCode == 403) throw const AccountTurnedOff();
      if (e.statusCode == 429) throw const TooManyTries();
      if (e.statusCode == 400 || e.statusCode == 401) {
        // On a server without any account every password is wrong.
        if (await setupNeeded(client)) throw ServerNeedsSetup(url);
        throw const InvalidCredentials();
      }
      rethrow;
    }
    await _open(url, client, auth, password: password);
  }

  /// Whether this session began by setting up the server.
  bool get justSetUp => _justSetUp;
  bool _justSetUp = false;

  /// Makes sure that [serverUrl] is a server nobody has set up yet.
  /// Throws a [ServerCheckFailure] or a [SetupFailure].
  Future<void> checkNewServer(String serverUrl) async {
    final (url: _, :client) = await _connect(serverUrl);
    if (!await setupNeeded(client)) throw SetupFailure.alreadySetUp;
  }

  /// Sets up the new server at [serverUrl] and signs in to it.
  ///
  /// Throws a [ServerCheckFailure] or a [SetupFailure].
  Future<void> setUp({
    required String serverUrl,
    required NewServer server,
  }) async {
    final (:url, :client) = await _connect(serverUrl);
    final auth = await setUpServer(client, server);
    client.pb.authStore.save(auth.token, auth.record);
    _justSetUp = true;
    await _open(url, client, auth);
  }

  /// Replaces the temporary password by [chosen] and signs in with it.
  ///
  /// [temporary] is needed when [MustChoosePassword.asksForTemporary].
  Future<void> choosePassword(String chosen, {String? temporary}) async {
    final waiting = state as MustChoosePassword;
    final client = _limited!;
    if (chosen == _temporary) throw const SamePassword();
    await _replacePassword(client, temporary ?? _temporary ?? '', chosen);
    try {
      await signIn(
        serverUrl: waiting.serverUrl,
        email: waiting.email,
        password: chosen,
      );
    } on Object {
      // The new password holds. Signing in with it can be tried again.
      await signOut();
    }
  }

  Future<void> _replacePassword(
    NenapuClient client,
    String current,
    String chosen,
  ) async {
    try {
      await client.guard(
        () => client.pb
            .collection('users')
            .update(
              client.pb.authStore.record!.id,
              body: {
                'oldPassword': current,
                'password': chosen,
                'passwordConfirm': chosen,
              },
            ),
      );
    } on ClientException catch (e) {
      if (e.statusCode == 0) throw ServerCheckFailure.unreachable;
      final data = e.response['data'];
      if (data is Map && data.containsKey('oldPassword')) {
        throw const WrongPassword();
      }
      rethrow;
    }
  }

  /// Changes the name of the signed-in account.
  Future<void> rename(String name) async {
    final client = this.client!;
    final record = await client.guard(
      () => client.pb
          .collection('users')
          .update(client.pb.authStore.record!.id, body: {'name': name.trim()}),
    );
    final token = client.pb.authStore.token;
    client.pb.authStore.save(token, record);
    await _save(client.baseUrl, RecordAuth(token: token, record: record));
  }

  /// Changes the password of the signed-in account. This ends every
  /// session, so this device signs in again right away.
  Future<void> changePassword({
    required String current,
    required String chosen,
  }) async {
    final client = this.client!;
    final signedIn = state as SignedIn;
    final email = client.pb.authStore.record!.getStringValue('email');
    // Until the new session is there, being refused is expected.
    _renewing = true;
    try {
      await _replacePassword(client, current, chosen);
      final auth = await client.pb
          .collection('users')
          .authWithPassword(email, chosen);
      await _save(signedIn.serverUrl, auth);
      // Told anew, so that backup carries on if it was refused just now.
      state = SignedIn(userId: signedIn.userId, serverUrl: signedIn.serverUrl);
    } finally {
      _renewing = false;
    }
  }

  void _sessionEnded() {
    if (!_renewing) signOut().ignore();
  }

  /// Renews the session and learns what an admin has changed about the
  /// account. Without a connection everything stays as it was. Returns
  /// whether the server answered and still knows this session.
  Future<bool> refresh() async {
    final client = this.client;
    final signedIn = state;
    if (client == null || signedIn is! SignedIn) return false;
    try {
      final auth = await client.guard(
        () => client.pb.collection('users').authRefresh(),
      );
      if (identical(client, this.client)) await _save(signedIn.serverUrl, auth);
      return true;
    } on Object {
      // A session that has ended was dealt with by the client.
      return false;
    }
  }

  /// Finds the server that [serverUrl] means.
  Future<({String url, NenapuClient client})> _connect(String serverUrl) async {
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
    return (url: url, client: client);
  }

  /// Starts the session in [auth]. [password] is what it was opened
  /// with, if that may be a temporary one.
  Future<void> _open(
    String url,
    NenapuClient client,
    RecordAuth auth, {
    String? password,
  }) async {
    await _save(url, auth);
    if (auth.record.getBoolValue(_mustChange)) {
      _limited = client;
      _temporary = password;
      state = MustChoosePassword(
        email: auth.record.getStringValue('email'),
        serverUrl: url,
        asksForTemporary: password == null,
      );
      return;
    }
    _limited = null;
    _temporary = null;
    _client = client;
    state = SignedIn(userId: auth.record.id, serverUrl: url);
  }

  Future<void> _save(String url, RecordAuth auth) =>
      ref.read(sessionStoreProvider).write(encodeSession(url, auth));

  /// Restores the saved session, if there is one. Makes no network
  /// call: a stale session is discovered by the first real request.
  Future<void> restore() async {
    final store = ref.read(sessionStoreProvider);
    final saved = await store.read();
    if (saved == null) return;

    final restored = restoreSession(
      saved,
      evenTemporary: true,
      httpClientFactory: ref.read(httpClientFactoryProvider),
      onUnauthorized: _sessionEnded,
    );
    if (restored == null) {
      // Unreadable saved data is worthless; start signed out.
      await store.clear();
      return;
    }
    if (restored.mustChoosePassword) {
      _limited = restored.client;
      state = MustChoosePassword(
        email: restored.client.pb.authStore.record!.getStringValue('email'),
        serverUrl: restored.serverUrl,
        asksForTemporary: true,
      );
      return;
    }
    _client = restored.client;
    state = SignedIn(userId: restored.userId, serverUrl: restored.serverUrl);
  }

  Future<void> signOut() async {
    _justSetUp = false;
    _client = null;
    _limited = null;
    _temporary = null;
    state = const SignedOut();
    await ref.read(sessionStoreProvider).clear();
    // Whoever has the phone next should not find the photos on it.
    ref.read(forgetImagesProvider)().ignore();
  }

  NenapuClient _newClient(String url, AuthStore authStore) => NenapuClient(
    url,
    authStore: authStore,
    httpClientFactory: ref.read(httpClientFactoryProvider),
    onUnauthorized: _sessionEnded,
  );
}
