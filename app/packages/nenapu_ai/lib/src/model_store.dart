import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'model_catalog.dart';

/// A model file could not be fetched.
class ModelDownloadFailed implements Exception {
  const ModelDownloadFailed(this.file, this.status);

  final ModelFile file;

  /// The HTTP status the download answered with.
  final int status;

  @override
  String toString() => 'Downloading ${file.name} failed with status $status.';
}

/// A downloaded model file does not match its pinned SHA-256.
class ModelCheckFailed implements Exception {
  const ModelCheckFailed(this.file);

  final ModelFile file;

  @override
  String toString() => '${file.name} does not match its expected checksum.';
}

/// Keeps model files in one directory on the device.
///
/// The directory and the HTTP client are passed in, so the package
/// needs no platform plugin to find a folder.
class ModelStore {
  ModelStore(this.dir, this.client);

  final Directory dir;
  final http.Client client;

  File _final(ModelFile file) => File('${dir.path}/${file.name}');

  /// Whether [file] has been downloaded and checked.
  Future<bool> has(ModelFile file) => _final(file).exists();

  // Downloads in flight, by file name, so that two callers asking for
  // the same file share one download instead of racing on the
  // temporary file.
  final _inFlight = <String, Future<File>>{};

  /// Returns [file] from disk, downloading it first if needed.
  ///
  /// The download goes to a temporary name and is renamed only after
  /// its size and SHA-256 match, so a file at the final name is always
  /// whole. [onProgress] is called with bytes received and the total;
  /// when two callers wait on one download, only the first caller's
  /// [onProgress] is used.
  Future<File> ensure(
    ModelFile file, {
    void Function(int received, int total)? onProgress,
  }) {
    final running = _inFlight[file.name];
    if (running != null) return running;
    final download = _download(file, onProgress).whenComplete(() {
      // Block body on purpose: an arrow function here would return the
      // removed future (this very download) to whenComplete, which
      // would then wait for it and never finish.
      _inFlight.remove(file.name);
    });
    _inFlight[file.name] = download;
    return download;
  }

  Future<File> _download(
    ModelFile file,
    void Function(int received, int total)? onProgress,
  ) async {
    final target = _final(file);
    if (await target.exists()) return target;

    await dir.create(recursive: true);
    final part = File('${target.path}.part');
    if (await part.exists()) await part.delete();

    final response = await client.send(http.Request('GET', file.url));
    if (response.statusCode != 200) {
      await response.stream.drain<void>();
      throw ModelDownloadFailed(file, response.statusCode);
    }

    final digestSink = _DigestSink();
    final hasher = sha256.startChunkedConversion(digestSink);
    final out = part.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.stream) {
        out.add(chunk);
        hasher.add(chunk);
        received += chunk.length;
        onProgress?.call(received, file.bytes);
      }
      await out.close();
    } catch (_) {
      try {
        await out.close();
      } catch (_) {}
      if (await part.exists()) await part.delete();
      rethrow;
    }
    hasher.close();

    if (received != file.bytes || digestSink.value.toString() != file.sha256) {
      await part.delete();
      throw ModelCheckFailed(file);
    }
    return part.rename(target.path);
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
