import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/auth/sign_in_screen.dart';

void main() {
  final served = Uri.parse('http://192.168.1.152:8090/#/sign-in');

  test('a gallery served by the server starts with that server', () {
    expect(
      initialServerAddress(isWeb: true, isRelease: true, base: served),
      'http://192.168.1.152:8090',
    );
  });

  test('the phone app starts empty', () {
    expect(
      initialServerAddress(isWeb: false, isRelease: true, base: served),
      '',
    );
  });

  test(
    'a development web build starts empty, since its address is not a server',
    () {
      expect(
        initialServerAddress(
          isWeb: true,
          isRelease: false,
          base: Uri.parse('http://localhost:54321/'),
        ),
        '',
      );
    },
  );

  test('a page opened from a file has no server to suggest', () {
    expect(
      initialServerAddress(
        isWeb: true,
        isRelease: true,
        base: Uri.parse('file:///tmp/index.html'),
      ),
      '',
    );
  });
}
