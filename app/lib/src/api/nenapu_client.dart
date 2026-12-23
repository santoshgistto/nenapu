import 'package:http/http.dart' as http;
import 'package:pocketbase/pocketbase.dart';

import 'server_url.dart';

/// The server rejected the session; the user has to sign in again.
class Unauthorized implements Exception {
  const Unauthorized();
}

/// Whether the signed-in account already holds a file.
class ExistsResult {
  const ExistsResult({required this.exists, required this.id});

  final bool exists;

  /// The asset's id, or empty when [exists] is false.
  final String id;
}

/// Everything the app says to a Nenapu server goes through here.
class NenapuClient {
  NenapuClient(
    this.baseUrl, {
    http.Client Function()? httpClientFactory,
    AuthStore? authStore,
    this.onUnauthorized,
  }) : pb = PocketBase(
         baseUrl,
         authStore: authStore,
         httpClientFactory: httpClientFactory,
       );

  final String baseUrl;
  final PocketBase pb;

  /// Called when any request is answered with 401.
  final void Function()? onUnauthorized;

  /// Confirms that [baseUrl] is a reachable Nenapu server.
  ///
  /// Throws a [ServerCheckFailure] otherwise.
  Future<void> checkServer() async {
    try {
      await pb.send<dynamic>('/api/health');
    } on ClientException catch (e) {
      throw e.statusCode == 0
          ? ServerCheckFailure.unreachable
          : ServerCheckFailure.notNenapu;
    }

    // Only Nenapu has this route, and it answers 401 to a caller that
    // is not signed in. Asked without a session on purpose.
    final probe = PocketBase(baseUrl, httpClientFactory: pb.httpClientFactory);
    try {
      await probe.send<dynamic>(
        '/api/nenapu/assets/exists',
        query: {'sha256': '0' * 64},
      );
    } on ClientException catch (e) {
      if (e.statusCode == 401) return;
      throw e.statusCode == 0
          ? ServerCheckFailure.unreachable
          : ServerCheckFailure.notNenapu;
    }
    throw ServerCheckFailure.notNenapu;
  }

  /// Whether this account already holds a file with [sha256].
  Future<ExistsResult> exists(String sha256) => guard(() async {
    final body = await pb.send<Map<String, dynamic>>(
      '/api/nenapu/assets/exists',
      query: {'sha256': sha256},
    );
    return ExistsResult(
      exists: body['exists'] == true,
      id: (body['id'] as String?) ?? '',
    );
  });

  /// Runs [request], turning a 401 into [Unauthorized] after telling
  /// [onUnauthorized] about it. Every authenticated call uses this.
  Future<T> guard<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on ClientException catch (e) {
      if (e.statusCode == 401) {
        onUnauthorized?.call();
        throw const Unauthorized();
      }
      rethrow;
    }
  }
}
