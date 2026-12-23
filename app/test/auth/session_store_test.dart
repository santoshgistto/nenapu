import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/auth/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the browser store keeps, returns and clears the session', () async {
    const store = BrowserSessionStore();
    expect(await store.read(), isNull);

    await store.write('{"token":"t"}');
    expect(await store.read(), '{"token":"t"}');
    expect(
      await const BrowserSessionStore().read(),
      '{"token":"t"}',
      reason: 'it survives a reload',
    );

    await store.clear();
    expect(await store.read(), isNull);
  });

  test('a browser does not use the keychain store, which needs https', () {
    expect(defaultSessionStore(web: true), isA<BrowserSessionStore>());
    expect(defaultSessionStore(web: false), isA<SecureSessionStore>());
  });
}
