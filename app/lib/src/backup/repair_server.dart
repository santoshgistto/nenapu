import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:nenapu_media/nenapu_media.dart' show TakenFrom;
import 'package:path/path.dart' as p;
import 'package:pocketbase/pocketbase.dart';

import '../api/nenapu_client.dart';

/// The server gave no answer.
class ServerAway implements Exception {
  const ServerAway();
}

/// The connection ended while a file was being sent.
class FileNotSent implements Exception {
  const FileNotSent(this.cause);

  final Object cause;
}

/// What completing a backup needs from the server.
///
/// Everything throws [Unauthorized] when the session is over, [ServerAway]
/// when there is no answer, and something else when the server fails.
abstract interface class RepairServer {
  /// What the account has under a fingerprint.
  Future<ExistsResult> look(String sha256);

  /// Changes what is given.
  Future<void> correct(
    String id, {
    DateTime? takenAt,
    TakenFrom? takenFrom,
    ({double lat, double lon})? place,
  });

  Future<void> addPreview(String id, List<int> jpeg);

  /// Sends the whole file. False when the server keeps its own, because
  /// this one differs in more than what was blanked.
  Future<bool> complete(String id, String sha256, File original);
}

class HttpRepairServer implements RepairServer {
  const HttpRepairServer(this._client);

  final NenapuClient _client;

  Future<T> _ask<T>(Future<T> Function() request) async {
    try {
      return await _client.guard(request);
    } on ClientException catch (e) {
      if (e.statusCode == 0) throw const ServerAway();
      rethrow;
    }
  }

  @override
  Future<ExistsResult> look(String sha256) =>
      _ask(() => _client.exists(sha256));

  @override
  Future<void> correct(
    String id, {
    DateTime? takenAt,
    TakenFrom? takenFrom,
    ({double lat, double lon})? place,
  }) => _ask(
    () => _client.pb
        .collection('assets')
        .update(
          id,
          body: {
            'taken_at': ?takenAt?.toUtc().toIso8601String().replaceFirst(
              'T',
              ' ',
            ),
            'taken_from': ?takenFrom?.name,
            'lat': ?place?.lat,
            'lon': ?place?.lon,
          },
        ),
  );

  @override
  Future<void> addPreview(String id, List<int> jpeg) => _ask(
    () => _client.pb
        .collection('assets')
        .update(
          id,
          files: [
            http.MultipartFile.fromBytes(
              'preview',
              jpeg,
              filename: 'preview.jpg',
              contentType: MediaType('image', 'jpeg'),
            ),
          ],
        ),
  );

  @override
  Future<bool> complete(String id, String sha256, File original) =>
      _ask(() async {
        final request =
            http.MultipartRequest(
                'POST',
                Uri.parse('${_client.baseUrl}/api/nenapu/assets/$id/original'),
              )
              ..headers['Authorization'] = _client.pb.authStore.token
              ..fields['sha256'] = sha256
              ..files.add(
                // Streamed, so a large video is never held in memory.
                http.MultipartFile(
                  'original',
                  original.openRead(),
                  await original.length(),
                  filename: p.basename(original.path),
                ),
              );
        final http.Client client = _client.pb.httpClientFactory();
        final int status;
        final String body;
        try {
          final response = await client.send(request);
          status = response.statusCode;
          body = await response.stream.bytesToString();
        } on Object catch (error) {
          // The server answered a moment ago, so this counts as a try of
          // this file: something between may not let it through.
          throw FileNotSent(error);
        } finally {
          client.close();
        }
        return switch (status) {
          200 => (jsonDecode(body) as Map<String, dynamic>)['replaced'] == true,
          // Not the same photo; deleted meanwhile; too large for whatever
          // stands before the server.
          409 || 404 || 413 => false,
          _ => throw ClientException(statusCode: status),
        };
      });
}
