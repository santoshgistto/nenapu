import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import 'memory.dart';

class MemoriesRepository {
  MemoriesRepository(this._client);

  final NenapuClient _client;
  static const _path = '/api/nenapu/memories';

  /// The memories for the day it is at [now], on this device's clock.
  /// None from a server that is too old to have any.
  Future<List<Memory>> forDay(DateTime now) async {
    try {
      final body = await _client.guard(
        () => _client.pb.send<dynamic>(
          _path,
          query: {
            'date': dayParameter(now),
            'offset': '${now.timeZoneOffset.inMinutes}',
          },
        ),
      );
      // An older server answers unknown addresses with the gallery's page.
      if (body is! Map<String, dynamic>) return const [];
      return [
        for (final item in body['items'] as List)
          if (Memory.fromJson(item as Map<String, dynamic>) case final memory?
              when memory.assets.isNotEmpty)
            memory,
      ];
    } on ClientException catch (e) {
      if (e.statusCode == 404) return const [];
      rethrow;
    }
  }

  /// Sends the days of [memory] away, from every later memory too, or the
  /// person it is about.
  /// Returns what [show] needs to bring them back.
  Future<String> hide(Memory memory) => _client.guard(() async {
    final body = await _client.pb.send<Map<String, dynamic>>(
      '$_path/hidden',
      method: 'POST',
      body: switch (memory.person) {
        final person? => {'person': person.id},
        null => {
          'from': dayParameter(memory.from),
          'to': dayParameter(memory.to),
        },
      },
    );
    return body['id'] as String;
  });

  Future<void> show(String id) => _client.guard(
    () => _client.pb.send<void>('$_path/hidden/$id', method: 'DELETE'),
  );
}

/// Only read while signed in.
final memoriesRepositoryProvider = Provider<MemoriesRepository>(
  (ref) => MemoriesRepository(ref.watch(nenapuClientProvider)!),
);
