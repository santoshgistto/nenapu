/// Why an address cannot be used as a Nenapu server.
enum ServerCheckFailure implements Exception {
  /// Nothing answered, or the address cannot be understood.
  unreachable,

  /// Something answered, but it is not a Nenapu server.
  notNenapu,

  /// Plain http to an address outside the home network.
  insecureNotAllowed,

  /// A Nenapu server, but newer than this app.
  appIsOld,

  /// A Nenapu server, but older than this app.
  serverIsOld,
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

/// The addresses to try, in order, for what the user typed.
///
/// A typed scheme is respected exactly. Without one, `https://` is
/// tried first; for a home-network address `http://` follows, because a
/// server at home usually has no certificate. A public address is never
/// tried over plain http.
List<String> serverUrlCandidates(String input) {
  final text = input.trim();
  if (text.contains('://')) return [normalizeServerUrl(text)];

  final secure = normalizeServerUrl(text);
  if (!_isHomeNetwork(Uri.parse(secure).host)) return [secure];
  return [secure, normalizeServerUrl('http://$text')];
}

/// Whether [host] is on the home network: this machine, a `.local`
/// name, or a private or link-local address. Also in a Tailscale network,
/// which encrypts everything by itself.
///
/// Parsed by hand so it also runs in a browser, where `dart:io` does
/// not exist.
bool _isHomeNetwork(String host) {
  final name = host.toLowerCase();
  if (name == 'localhost' || name.endsWith('.local')) return true;
  if (name.endsWith('.ts.net')) return true;

  final v4 = _parseIPv4(name);
  if (v4 != null) {
    return v4[0] == 127 ||
        v4[0] == 10 ||
        (v4[0] == 172 && v4[1] >= 16 && v4[1] <= 31) ||
        (v4[0] == 192 && v4[1] == 168) ||
        (v4[0] == 100 && v4[1] >= 64 && v4[1] <= 127) ||
        (v4[0] == 169 && v4[1] == 254);
  }

  if (!name.contains(':')) return false;
  final List<int> v6;
  try {
    v6 = Uri.parseIPv6Address(name);
  } on FormatException {
    return false;
  }
  final isLoopback = v6.take(15).every((b) => b == 0) && v6[15] == 1;
  final isUniqueLocal = (v6[0] & 0xfe) == 0xfc; // fc00::/7
  final isLinkLocal = v6[0] == 0xfe && (v6[1] & 0xc0) == 0x80; // fe80::/10
  return isLoopback || isUniqueLocal || isLinkLocal;
}

/// The four numbers of a dotted IPv4 address, or null if [host] is not
/// one.
List<int>? _parseIPv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return null;
  final numbers = <int>[];
  for (final part in parts) {
    if (part.isEmpty || part.length > 3) return null;
    final n = int.tryParse(part);
    if (n == null || n < 0 || n > 255 || part.contains(RegExp(r'[^0-9]'))) {
      return null;
    }
    numbers.add(n);
  }
  return numbers;
}
