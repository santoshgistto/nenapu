import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/api/server_url.dart';

void main() {
  test('an address without a scheme gets https', () {
    expect(
      normalizeServerUrl('photos.example.com'),
      'https://photos.example.com',
    );
  });

  test('surrounding spaces and trailing slashes are dropped', () {
    expect(
      normalizeServerUrl('  https://photos.example.com/  '),
      'https://photos.example.com',
    );
  });

  test('a port is kept', () {
    expect(
      normalizeServerUrl('photos.example.com:8090'),
      'https://photos.example.com:8090',
    );
  });

  test('http is allowed for home-network addresses', () {
    for (final address in [
      'http://192.168.1.20:8090',
      'http://10.0.0.5:8090',
      'http://100.101.102.103:8090',
      'http://raspberrypi.tail1234.ts.net:8090',
      'http://172.16.4.4:8090',
      'http://172.31.255.1',
      'http://localhost:8090',
      'http://127.0.0.1:8090',
      'http://raspberrypi.local:8090',
      'http://[::1]:8090',
      'http://[fd12:3456:789a::1]:8090',
      'http://[fe80::1]:8090',
      'http://169.254.10.10:8090',
    ]) {
      expect(normalizeServerUrl(address), address, reason: address);
    }
  });

  test('http to a public address is refused', () {
    for (final address in [
      'http://photos.example.com',
      'http://8.8.8.8:8090',
      'http://172.32.0.1',
      'http://192.169.1.1',
      'http://[2001:db8::1]:8090',
      'http://10.0.0.5.example.com',
      'http://100.63.0.1',
      'http://100.128.0.1',
      'http://ts.net.example.com',
      'http://256.1.1.1',
      'http://local',
    ]) {
      expect(
        () => normalizeServerUrl(address),
        throwsA(ServerCheckFailure.insecureNotAllowed),
        reason: address,
      );
    }
  });

  group('serverUrlCandidates', () {
    test('a bare home-network address tries https, then http', () {
      expect(serverUrlCandidates('192.168.1.20:8090'), [
        'https://192.168.1.20:8090',
        'http://192.168.1.20:8090',
      ]);
      expect(serverUrlCandidates('localhost:8090'), [
        'https://localhost:8090',
        'http://localhost:8090',
      ]);
      expect(serverUrlCandidates('raspberrypi.local'), [
        'https://raspberrypi.local',
        'http://raspberrypi.local',
      ]);
    });

    test('a bare public address is https only', () {
      expect(serverUrlCandidates('photos.example.com'), [
        'https://photos.example.com',
      ]);
    });

    test('a typed scheme is respected exactly', () {
      expect(serverUrlCandidates('https://192.168.1.20:8090'), [
        'https://192.168.1.20:8090',
      ]);
      expect(serverUrlCandidates('http://192.168.1.20:8090'), [
        'http://192.168.1.20:8090',
      ]);
    });

    test('http to a public address is still refused', () {
      expect(
        () => serverUrlCandidates('http://photos.example.com'),
        throwsA(ServerCheckFailure.insecureNotAllowed),
      );
    });
  });

  test('the address rules use no dart:io, so they work in a browser', () {
    final source = File('lib/src/api/server_url.dart').readAsStringSync();
    expect(source.contains("import 'dart:io'"), isFalse);
  });

  test('empty or unusable addresses are refused as unreachable', () {
    for (final address in ['', '   ', 'ftp://example.com', 'http://']) {
      expect(
        () => normalizeServerUrl(address),
        throwsA(ServerCheckFailure.unreachable),
        reason: '"$address"',
      );
    }
  });
}
