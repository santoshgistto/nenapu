import 'dart:convert';

/// Hands out the short-lived token that every file request needs,
/// asking the server for a new one only shortly before the current one
/// expires.
class FileTokenProvider {
  FileTokenProvider(this._fetch, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// A token this close to expiry is replaced, so a request started
  /// with it still has time to finish.
  static const margin = Duration(seconds: 30);

  final Future<String> Function() _fetch;
  final DateTime Function() _now;

  String? _token;
  DateTime? _expires;
  Future<String>? _pending;

  /// The token in hand, or null when a new one has to be fetched. Lets
  /// a picture that is already loaded be drawn without waiting.
  String? get current {
    final expires = _expires;
    if (expires == null || !_now().isBefore(expires.subtract(margin))) {
      return null;
    }
    return _token;
  }

  Future<String> token() {
    final token = current;
    if (token != null) return Future.value(token);
    // Callers that arrive while a request is in flight share it.
    return _pending ??= _refresh().whenComplete(() => _pending = null);
  }

  /// Forgets the current token, so the next call fetches a new one.
  void invalidate() {
    _token = null;
    _expires = null;
  }

  Future<String> _refresh() async {
    final token = await _fetch();
    _token = token;
    // A token whose expiry cannot be read is used once and not kept.
    _expires = _expiryOf(token) ?? _now();
    return token;
  }

  static DateTime? _expiryOf(String jwt) {
    final parts = jwt.split('.');
    if (parts.length != 3) return null;
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      ) as Map<String, dynamic>;
      final exp = payload['exp'];
      if (exp is! num) return null;
      return DateTime.fromMillisecondsSinceEpoch(
        exp.toInt() * 1000,
        isUtc: true,
      );
    } on Object {
      return null;
    }
  }
}
