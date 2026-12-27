import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:path/path.dart' as p;

import '../api/nenapu_client.dart';
import '../library/asset.dart';
import 'uploader.dart';

/// Sends an item to the server in one request, streaming the original
/// from disk so a large video is never held in memory.
///
/// The upload runs inside the app, so it only makes progress while the
/// app is running.
class HttpUploader implements Uploader {
  HttpUploader(this._client, {this.stallLimit});

  final NenapuClient _client;

  /// Gives up, as something to try again, when nothing has moved for
  /// this long. For uploads somebody is waiting for; without it a dead
  /// connection is waited on for as long as the system allows.
  final Duration? stallLimit;

  @override
  Future<UploadResult> upload(UploadJob job) async {
    final int length;
    try {
      length = await job.original.length();
    } on FileSystemException {
      return const UploadRejected('The file is no longer on this phone.');
    }

    final stalled = Completer<UploadResult>();
    Timer? timer;
    void moved() {
      final limit = stallLimit;
      if (limit == null) return;
      timer?.cancel();
      timer = Timer(limit, () {
        if (!stalled.isCompleted) {
          stalled.complete(
            const UploadRetryable('The server stopped answering.'),
          );
        }
      });
    }

    final request =
        _WatchedRequest(
            Uri.parse('${_client.baseUrl}/api/collections/assets/records'),
            onSent: moved,
          )
          ..headers['Authorization'] = _client.pb.authStore.token
          ..fields.addAll(_fields(job))
          ..files.add(
            http.MultipartFile(
              'original',
              job.original.openRead(),
              length,
              filename: p.basename(job.original.path),
            ),
          );
    final preview = job.preview;
    if (preview != null && preview.isNotEmpty) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'preview',
          preview,
          filename: 'preview.jpg',
          contentType: MediaType('image', 'jpeg'),
        ),
      );
    }

    final http.Client httpClient = _client.pb.httpClientFactory();
    moved();
    try {
      return await Future.any([_send(httpClient, request), stalled.future]);
    } finally {
      timer?.cancel();
      // Also ends a request that was given up on.
      httpClient.close();
    }
  }

  static Future<UploadResult> _send(
    http.Client client,
    http.BaseRequest request,
  ) async {
    try {
      final response = await client.send(request);
      final body = await response.stream.bytesToString();
      return _result(response.statusCode, body);
    } on Object {
      return const UploadRetryable("Couldn't reach the server.");
    }
  }

  /// The record's fields. Details the phone did not know are left out,
  /// so the server stores them as empty.
  static Map<String, String> _fields(UploadJob job) {
    final takenAt = job.takenAt;
    return {
      'owner': job.ownerId,
      'sha256': job.sha256,
      'kind': job.kind == AssetKind.video ? 'video' : 'photo',
      if (takenAt != null)
        'taken_at': takenAt.toUtc().toIso8601String().replaceFirst('T', ' '),
      'taken_from': ?job.takenFrom?.name,
      if (job.width > 0) 'width': '${job.width}',
      if (job.height > 0) 'height': '${job.height}',
      if (job.duration > Duration.zero)
        'duration': '${job.duration.inMilliseconds / 1000}',
      if (job.lat != 0 || job.lon != 0) ...{
        'lat': '${job.lat}',
        'lon': '${job.lon}',
      },
    };
  }

  static UploadResult _result(int status, String body) {
    Map<String, dynamic> json = const {};
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) json = decoded;
    } on FormatException {
      // Not JSON; the status code alone decides.
    }

    if (status == 200) {
      final id = json['id'];
      return id is String && id.isNotEmpty
          ? UploadCreated(id)
          : const UploadRetryable('The server gave an unexpected answer.');
    }
    if (status == 401) return const UploadUnauthorized();
    if (status == 507) return const UploadServerFull();
    if (status == 413) {
      return const UploadRejected('The server says this file is too large.');
    }
    if (status == 400 || status == 403 || status == 404) {
      final data = json['data'];
      final fields = data is Map<String, dynamic> ? data : const {};
      final sha = fields['sha256'];
      // Only a uniqueness failure means "already there". Any other
      // complaint about the fingerprint is a real rejection.
      if (sha is Map && sha['code'] == 'validation_not_unique') {
        return const UploadDuplicate();
      }
      // Changed on the phone while it was being sent. It is read anew.
      if (sha is Map && sha['code'] == 'validation_other_file') {
        return const UploadRetryable('It changed while it was being sent.');
      }
      final reasons = [
        for (final entry in fields.entries)
          if (entry.value case {'message': final String message})
            '${entry.key}: $message',
      ];
      return UploadRejected(
        reasons.isEmpty
            ? 'The server refused this file.'
            : 'The server refused this file (${reasons.join('; ')})',
      );
    }
    return UploadRetryable('The server had a problem ($status).');
  }
}

/// A form upload that reports every piece as it is sent.
class _WatchedRequest extends http.MultipartRequest {
  _WatchedRequest(Uri url, {required this.onSent}) : super('POST', url);

  final void Function() onSent;

  @override
  http.ByteStream finalize() => http.ByteStream(
    super.finalize().map((piece) {
      onSent();
      return piece;
    }),
  );
}
