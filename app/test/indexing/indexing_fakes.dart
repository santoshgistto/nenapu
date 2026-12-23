import 'dart:convert';
import 'dart:typed_data';

import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:pocketbase/pocketbase.dart';

import '../fake_server.dart';

/// A client signed in to [server].
NenapuClient clientFor(FakeServer server) => NenapuClient(
  'https://photos.example.com',
  authStore: AuthStore()
    ..save(FakeServer.token, RecordModel.fromJson({'id': FakeServer.userId})),
  httpClientFactory: server.client,
);

/// Stands in for the models: every picture gets the same direction.
class FakeEmbedder implements Embedder {
  /// How many pictures were embedded.
  int images = 0;
  bool closed = false;

  @override
  Future<Float32List> image(Float32List input) async {
    images++;
    return Float32List(vectorLength)..[0] = 1;
  }

  /// The searches that were embedded, as typed.
  final queries = <String>[];

  @override
  Future<Float32List> text(String query) async {
    queries.add(query);
    return Float32List(vectorLength)..[0] = 1;
  }

  @override
  Future<void> close() async => closed = true;
}

/// Picture preparation that needs no real JPEG. Bytes that spell
/// "broken" are refused the way an undecodable file is.
Float32List fakePrepare(Uint8List bytes) {
  if (utf8.decode(bytes, allowMalformed: true) == 'broken') {
    throw const NotAPicture();
  }
  return Float32List(0);
}
