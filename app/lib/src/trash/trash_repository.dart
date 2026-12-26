import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../library/asset.dart';

/// How much is in the trash.
class TrashSummary {
  const TrashSummary({
    required this.total,
    required this.bytes,
    required this.days,
    required this.until,
  });

  final int total;

  /// What it uses on the server.
  final int bytes;

  /// How long something stays before it is deleted for good.
  final int days;

  /// Names what this counted, so that emptying spares what is deleted
  /// later.
  final String until;
}

/// Part of what is in the trash, last deleted first.
class TrashPage {
  const TrashPage({
    required this.items,
    required this.more,
    required this.summary,
  });

  final List<Asset> items;
  final bool more;
  final TrashSummary summary;
}

/// The signed-in account's trash on the server.
class TrashRepository {
  TrashRepository(this._client);

  final NenapuClient _client;

  /// The most the server takes at once.
  static const mostAtOnce = 500;

  Future<Map<String, dynamic>?> _get(Map<String, String> query) async {
    try {
      final body = await _client.guard(
        () => _client.pb.send<dynamic>('/api/nenapu/trash', query: query),
      );
      // An older server answers unknown addresses with the gallery's page.
      return body is Map<String, dynamic> ? body : null;
    } on ClientException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  static TrashSummary _summary(Map<String, dynamic> body) => TrashSummary(
    total: body['total'] as int,
    bytes: body['bytes'] as int,
    days: body['days'] as int,
    until: body['until'] as String,
  );

  /// Null when the server is too old to have a trash.
  Future<TrashSummary?> summary() async {
    final body = await _get({'summary': '1'});
    return body == null ? null : _summary(body);
  }

  Future<TrashPage> list({int page = 1}) async {
    final body = await _get({'page': '$page'});
    if (body == null) throw StateError('This server has no trash.');
    return TrashPage(
      items: [
        for (final item in body['items'] as List)
          Asset.fromRecord(RecordModel.fromJson(item as Map<String, dynamic>)),
      ],
      more: body['more'] as bool,
      summary: _summary(body),
    );
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) =>
      _client.guard(
        () => _client.pb.send<Map<String, dynamic>>(
          '/api/nenapu/trash$path',
          method: 'POST',
          body: body,
        ),
      );

  /// At most [mostAtOnce], like the other two.
  Future<void> move(List<String> ids) => _post('', {'assets': ids});

  Future<void> restore(List<String> ids) => _post('/restore', {'assets': ids});

  /// Deletes photos in the trash for good.
  Future<void> delete(List<String> ids) => _delete({'assets': ids});

  /// Deletes everything that [counted] did for good.
  Future<void> empty(TrashSummary counted) =>
      _delete({'all': true, 'until': counted.until});

  /// The server does what it can in a limited time, so that no request
  /// takes minutes, and says when there is more.
  Future<void> _delete(Map<String, dynamic> body) async {
    while (true) {
      final answer = await _post('/delete', body);
      if (answer['more'] != true) return;
      if (answer['deleted'] == 0) throw StateError('Nothing was deleted.');
    }
  }
}

/// Only read while signed in.
final trashRepositoryProvider = Provider<TrashRepository>(
  (ref) => TrashRepository(ref.watch(nenapuClientProvider)!),
);
