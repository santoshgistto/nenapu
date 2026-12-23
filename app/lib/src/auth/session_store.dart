import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the signed-in session is kept between launches.
abstract class SessionStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}

/// Keeps the session in the phone's keychain / keystore.
class SecureSessionStore implements SessionStore {
  const SecureSessionStore([this._storage = const FlutterSecureStorage()]);

  static const _key = 'nenapu.session';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// Keeps the session in the browser's local storage.
///
/// The keychain store cannot be used in a browser: there it works only
/// on https or localhost, and a home server is usually opened on a
/// plain http address.
class BrowserSessionStore implements SessionStore {
  const BrowserSessionStore();

  static const _key = 'nenapu.session';

  @override
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> write(String value) async =>
      (await SharedPreferences.getInstance()).setString(_key, value);

  @override
  Future<void> clear() async =>
      (await SharedPreferences.getInstance()).remove(_key);
}

/// The store for this kind of device.
SessionStore defaultSessionStore({required bool web}) =>
    web ? const BrowserSessionStore() : const SecureSessionStore();

/// Keeps the session in memory only. For tests.
class MemorySessionStore implements SessionStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async => this.value = value;

  @override
  Future<void> clear() async => value = null;
}

final sessionStoreProvider = Provider<SessionStore>(
  (ref) => defaultSessionStore(web: kIsWeb),
);
