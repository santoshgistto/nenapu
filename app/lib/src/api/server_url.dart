import 'dart:io';

/// Why an address cannot be used as a Nenapu server.
enum ServerCheckFailure implements Exception {
  /// Nothing answered, or the address cannot be understood.
  unreachable,

  /// Something answered, but it is not a Nenapu server.
  notNenapu,

  /// Plain http to an address outside the home network.
  insecureNotAllowed,
}

/// Turns what the user typed into the server's base address.
///
/// An address without a scheme gets `https://`. Plain `http://` is
/// accepted only for home-network addresses, where there is usually no
/// certificate and the traffic never leaves the house.
String normalizeServerUrl(String input) {
  var text = input.trim();
  if (text.isEmpty) throw ServerCheckFailure.unreachable;
  if (!text.contains('://')) text = 'https://$text';

  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) throw ServerCheckFailure.unreachable;
  if (uri.scheme != 'https' && uri.scheme != 'http') {
    throw ServerCheckFailure.unreachable;
  }
  if (uri.scheme == 'http' && !_isHomeNetwork(uri.host)) {
    throw ServerCheckFailure.insecureNotAllowed;
  }

  final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
  final port = uri.hasPort ? ':${uri.port}' : '';
  var path = uri.path;
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  return '${uri.scheme}://$host$port$path';
}

bool _isHomeNetwork(String host) {
  final name = host.toLowerCase();
  if (name == 'localhost' || name.endsWith('.local')) return true;

  final address = InternetAddress.tryParse(name);
  if (address == null) return false;
  if (address.isLoopback) return true;
  if (address.type != InternetAddressType.IPv4) {
    // Unique local (fc00::/7) and link-local (fe80::/10) addresses.
    final first = address.rawAddress[0];
    final second = address.rawAddress[1];
    return (first & 0xfe) == 0xfc || (first == 0xfe && (second & 0xc0) == 0x80);
  }
  final b = address.rawAddress;
  return b[0] == 10 ||
      (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
      (b[0] == 192 && b[1] == 168) ||
      (b[0] == 169 && b[1] == 254);
}
