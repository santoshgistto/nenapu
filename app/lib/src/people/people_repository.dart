import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nenapu_ai/nenapu_ai.dart' show Rect4;
import 'package:pocketbase/pocketbase.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../library/asset.dart';
import 'person.dart';

/// The people in the signed-in account's photos, as the server groups
/// them.
class PeopleRepository {
  PeopleRepository(this._client);

  final NenapuClient _client;

  Future<T> _send<T>(String path, {String method = 'GET', Object? body}) =>
      _client.guard(
        () => _client.pb.send<T>(
          '/api/nenapu/$path',
          method: method,
          body: (body ?? const <String, dynamic>{}) as Map<String, dynamic>,
        ),
      );

  Future<List<Map<String, dynamic>>> _items(String path) async => [
    for (final item
        in (await _send<Map<String, dynamic>>(path))['items'] as List)
      item as Map<String, dynamic>,
  ];

  /// Everybody, hidden ones included. Null when the server is too old to
  /// know about people.
  Future<List<Person>?> list() async {
    try {
      final body = await _client.guard(
        () => _client.pb.send<dynamic>(
          '/api/nenapu/people',
          query: {'hidden': '1'},
        ),
      );
      // An older server answers unknown addresses with the gallery's page.
      if (body is! Map<String, dynamic>) return null;
      return [
        for (final item in body['items'] as List)
          Person.fromJson(item as Map<String, dynamic>),
      ];
    } on ClientException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<Person> get(String id) async =>
      Person.fromJson(await _send('people/$id'));

  /// All photos somebody is in, newest first.
  Future<PersonPhotos> photos(String id) async {
    final all = <Asset>[];
    final faces = <String, ({String id, Rect4 box})>{};
    for (var page = 1; ; page++) {
      final body = await _client.guard(
        () => _client.pb.send<Map<String, dynamic>>(
          '/api/nenapu/people/$id/assets',
          query: {'page': '$page'},
        ),
      );
      all.addAll([
        for (final item in body['items'] as List)
          Asset.fromRecord(RecordModel.fromJson(item as Map<String, dynamic>)),
      ]);
      for (final face
          in (body['faces'] as List? ?? const [])
              .cast<Map<String, dynamic>>()) {
        // The largest comes first, should they be in a photo twice.
        faces.putIfAbsent(
          face['asset'] as String,
          () =>
              (id: face['id'] as String, box: boxFromJson(face['box'] as List)),
        );
      }
      if (body['more'] != true) return PersonPhotos(all, faces);
    }
  }

  Future<Person> _edit(String id, Map<String, dynamic> change) async =>
      Person.fromJson(await _send('people/$id', method: 'PATCH', body: change));

  Future<Person> rename(String id, String name) => _edit(id, {'name': name});

  Future<Person> setHidden(String id, bool hidden) =>
      _edit(id, {'hidden': hidden});

  Future<Person> setCover(String id, String face) => _edit(id, {'cover': face});

  /// Makes two people one. What was [from] is gone afterwards; the name of
  /// [into] stays, unless only [from] has one.
  Future<Person> join({required String from, required String into}) async =>
      Person.fromJson(
        await _send('people/$into/join', method: 'POST', body: {'from': from}),
      );

  /// Takes somebody out of photos they are not in.
  Future<void> notIn(String id, List<String> assets) =>
      _send<void>('people/$id/not', method: 'POST', body: {'assets': assets});

  Future<List<PhotoFace>> faces(String assetId) async => [
    for (final item in await _items('assets/$assetId/faces'))
      PhotoFace.fromJson(item),
  ];

  /// Says who a face is: somebody known, or nobody that Nenapu thinks.
  Future<void> setPerson(String face, String? person) => _send<void>(
    'faces/$face/person',
    method: 'PUT',
    body: {'person': person},
  );

  /// Says that a face is somebody new.
  Future<void> setNewPerson(String face, String name) =>
      _send<void>('faces/$face/person', method: 'PUT', body: {'name': name});

  Future<List<PersonQuestion>> questions() async => [
    for (final item in await _items('people/questions'))
      PersonQuestion.fromJson(item),
  ];

  Future<void> answer(PersonQuestion question, {required bool same}) =>
      _send<void>(
        'people/questions',
        method: 'POST',
        body: {
          'person': question.person.id,
          if (question.face case final face?) 'face': face.id,
          if (question.other case final other?) 'other': other.id,
          'same': same,
        },
      );
}

/// Only read while signed in.
final peopleRepositoryProvider = Provider<PeopleRepository>(
  (ref) => PeopleRepository(ref.watch(nenapuClientProvider)!),
);
