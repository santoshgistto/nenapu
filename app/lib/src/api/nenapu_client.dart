import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:nenapu_media/nenapu_media.dart' show TakenFrom;
import 'package:pocketbase/pocketbase.dart';

import '../library/asset.dart';
import '../version/version.dart';
import 'file_token.dart';
import 'server_url.dart';

/// The server rejected the session; the user has to sign in again.
class Unauthorized implements Exception {
  const Unauthorized();
}

/// A protected file could not be downloaded.
class FileUnavailable implements Exception {
  const FileUnavailable(this.statusCode);

  final int statusCode;

  @override
  String toString() => 'FileUnavailable($statusCode)';
}

/// Whether the signed-in account already holds a file.
class ExistsResult {
  const ExistsResult({
    required this.exists,
    required this.id,
    this.trashed = false,
    this.preview = false,
    this.sha256 = '',
    this.takenAt,
    this.takenFrom,
    this.lat = 0,
    this.lon = 0,
    this.knowsDetails = false,
  });

  final bool exists;

  /// The asset's id, or empty when [exists] is false.
  final String id;

  /// Whether it is in the trash. A backup leaves it there.
  final bool trashed;

  /// Whether there is a picture to show for it.
  final bool preview;

  /// The fingerprint of the stored file. Another one than was asked for
  /// when the file has been replaced by the whole one.
  final String sha256;

  final DateTime? takenAt;
  final TakenFrom? takenFrom;
  final double lat;
  final double lon;

  /// Whether the server says all this. An older one does not, and cannot
  /// complete a backup either.
  final bool knowsDetails;
}

/// What a server says about itself.
class ServerVersion {
  const ServerVersion({this.fit, this.version = ''});

  /// See [Fitting]; null when it says none.
  final int? fit;

  /// Such as "0.1.0-beta.1"; empty when nobody is signed in.
  final String version;

  Fitting get fitting => Fitting.of(fit);

  bool get isMisfit => fitting != Fitting.fits;
}

/// Everything the app says to a Nenapu server goes through here.
class NenapuClient {
  NenapuClient(
    this.baseUrl, {
    http.Client Function()? httpClientFactory,
    AuthStore? authStore,
    this.onUnauthorized,
    DateTime Function()? now,
  }) : pb = PocketBase(
         baseUrl,
         authStore: authStore,
         httpClientFactory: httpClientFactory,
       ) {
    fileTokens = FileTokenProvider(
      () => guard(() => pb.files.getToken()),
      now: now,
    );
  }

  final String baseUrl;
  final PocketBase pb;

  /// Called when any request is answered with 401.
  final void Function()? onUnauthorized;

  /// Tokens for the server's protected files.
  late final FileTokenProvider fileTokens;

  /// The grid-sized square thumbnail of [asset]'s preview.
  Uri thumbUrl(Asset asset, String token) =>
      _fileUrl(asset.id, asset.previewFile, token, thumb: '300x300');

  /// A small copy of [asset]'s whole preview, not cropped, for the
  /// search index. The server offers exactly this size.
  Uri indexUrl(Asset asset, String token) =>
      _fileUrl(asset.id, asset.previewFile, token, thumb: '448x448f');

  /// The screen-sized JPEG preview of [asset].
  Uri previewUrl(Asset asset, String token) =>
      _fileUrl(asset.id, asset.previewFile, token);

  /// The file exactly as it was uploaded.
  Uri originalUrl(Asset asset, String token) =>
      _fileUrl(asset.id, asset.originalFile, token);

  Uri _fileUrl(String id, String filename, String token, {String? thumb}) {
    final base = Uri.parse(baseUrl);
    return base.replace(
      pathSegments: [
        ...base.pathSegments.where((s) => s.isNotEmpty),
        'api',
        'files',
        'assets',
        id,
        filename,
      ],
      queryParameters: {'thumb': ?thumb, 'token': token},
    );
  }

  /// Downloads a protected file. [url] builds the address from a token.
  ///
  /// The server answers 404 for a token it no longer accepts, so one
  /// refusal is retried with a fresh token before giving up.
  Future<Uint8List> download(Uri Function(String token) url) async {
    final http.Client client = pb.httpClientFactory();
    try {
      var response = await client.get(url(await fileTokens.token()));
      if (response.statusCode == 404 || response.statusCode == 401) {
        fileTokens.invalidate();
        response = await client.get(url(await fileTokens.token()));
      }
      if (response.statusCode != 200) {
        throw FileUnavailable(response.statusCode);
      }
      return response.bodyBytes;
    } finally {
      client.close();
    }
  }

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

    // Only Nenapu has this route. Asked without a session on purpose.
    final probe = NenapuClient(
      baseUrl,
      httpClientFactory: pb.httpClientFactory,
    );
    final ServerVersion version;
    try {
      version = await probe.serverVersion();
    } on ClientException catch (e) {
      throw e.statusCode == 0
          ? ServerCheckFailure.unreachable
          : ServerCheckFailure.notNenapu;
    }
    // Another kind of server, or a Nenapu from before the first beta.
    if (version.fit == null) throw ServerCheckFailure.notNenapu;
    switch (version.fitting) {
      case Fitting.fits:
        return;
      case Fitting.appIsOld:
        throw ServerCheckFailure.appIsOld;
      case Fitting.serverIsOld:
        throw ServerCheckFailure.serverIsOld;
    }
  }

  /// Which version the server is, and whether it fits this app.
  Future<ServerVersion> serverVersion() async {
    try {
      final body = await pb.send<dynamic>('/api/nenapu/version');
      return body is Map<String, dynamic>
          ? ServerVersion(
              fit: body['fit'] as int?,
              version: (body['version'] as String?) ?? '',
            )
          : const ServerVersion();
    } on ClientException catch (e) {
      if (e.statusCode == 404) return const ServerVersion();
      rethrow;
    }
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
      trashed: body['trashed'] == true,
      preview: body['preview'] == true,
      sha256: (body['sha256'] as String?) ?? '',
      takenAt: DateTime.tryParse((body['taken_at'] as String?) ?? ''),
      takenFrom: TakenFrom.values.asNameMap()[body['taken_from']],
      lat: (body['lat'] as num?)?.toDouble() ?? 0,
      lon: (body['lon'] as num?)?.toDouble() ?? 0,
      knowsDetails: body.containsKey('taken_from'),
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
