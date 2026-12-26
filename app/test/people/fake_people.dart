import 'dart:convert';

import 'package:http/http.dart' as http;

import '../fake_server.dart';

/// Somebody on the fake server.
class FakePerson {
  FakePerson(this.id, this.name, this.assets, {this.hidden = false});

  final String id;
  String name;

  /// The photos they are in. Their face in photo x has the id "x-id".
  List<String> assets;
  bool hidden;
  String? cover;
}

/// The routes about people, over a [FakeServer]'s photos.
class FakePeople {
  FakePeople(this.server) {
    server.peopleRoutes = handle;
  }

  final FakeServer server;
  final people = <FakePerson>[];

  /// Faces nobody has a name for: face id to photo.
  final strangers = <String, String>{};

  /// Questions as (person, other person or face id).
  final questions = <(String, {String? other, String? face})>[];
  final answers = <Map<String, dynamic>>[];

  /// Whether this server says where in their photos somebody is.
  bool sendsFaces = true;

  /// When set, every change is answered with a server error.
  bool refuses = false;

  /// Runs before the questions are answered, which can take its time.
  Future<void> Function()? beforeQuestions;

  FakePerson add(String id, String name, List<String> assets) {
    final person = FakePerson(id, name, assets);
    people.add(person);
    return person;
  }

  FakePerson? byId(String id) => people.where((p) => p.id == id).firstOrNull;

  Map<String, dynamic>? _asset(String id) =>
      server.assets.where((a) => a['id'] == id).firstOrNull;

  List<String> _live(FakePerson p) => [
    for (final a in p.assets)
      if (_asset(a) != null) a,
  ];

  Map<String, dynamic> _json(FakePerson p) {
    final live = _live(p);
    final cover = p.cover ?? '${live.first}-${p.id}';
    return {
      'id': p.id,
      'name': p.name,
      'hidden': p.hidden,
      'photos': live.length,
      'cover': {
        'face': cover,
        'box': [0.1, 0.1, 0.2, 0.2],
        'asset': _asset(cover.split('-').first),
      },
    };
  }

  Future<http.Response?> handle(http.Request request) async {
    if (request.url.path.endsWith('/people/questions') &&
        request.method == 'GET') {
      await beforeQuestions?.call();
    }
    return _handle(request);
  }

  http.Response? _handle(http.Request request) {
    final path = request.url.path;
    if (!path.startsWith('/api/nenapu/')) return null;
    final parts = path.substring('/api/nenapu/'.length).split('/');
    final body = request.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Map<String, dynamic>;
    http.Response ok(Object? json) => http.Response(
      jsonEncode(json),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    final gone = http.Response('{"status":404}', 404);
    final done = http.Response('', 204);
    if (refuses && request.method != 'GET') {
      return http.Response('{"status":500}', 500);
    }
    // What is in the trash may come back; the rest is gone for good.
    people.removeWhere((p) {
      p.assets.removeWhere(
        (a) => _asset(a) == null && !server.trash.any((t) => t['id'] == a),
      );
      return p.assets.isEmpty;
    });

    switch ((request.method, parts)) {
      case ('GET', ['people']):
        final sorted = people.where((p) => _live(p).isNotEmpty).toList()
          ..sort((a, b) {
            final named = (a.name.isEmpty ? 1 : 0) - (b.name.isEmpty ? 1 : 0);
            if (named != 0) return named;
            return b.assets.length - a.assets.length;
          });
        return ok({'items': sorted.map(_json).toList()});
      case ('GET', ['people', 'questions']):
        return ok({
          'items': [
            for (final (person, :other, :face) in questions)
              if (byId(person) case final p?)
                {
                  'person': _json(p),
                  'other': other == null ? null : _json(byId(other)!),
                  'face': face == null
                      ? null
                      : {
                          'id': face,
                          'box': [0.1, 0.1, 0.2, 0.2],
                          'asset': _asset(strangers[face]!),
                        },
                },
          ],
        });
      case ('POST', ['people', 'questions']):
        answers.add(body);
        questions.removeWhere(
          (q) =>
              q.$1 == body['person'] &&
              q.other == body['other'] &&
              q.face == body['face'],
        );
        if (body['same'] == true) {
          final person = byId(body['person'] as String)!;
          if (body['other'] case final String other) {
            person.assets.addAll(byId(other)!.assets);
            people.removeWhere((p) => p.id == other);
            questions.removeWhere((q) => q.other == other || q.$1 == other);
          } else {
            person.assets.add(strangers.remove(body['face'])!);
          }
        }
        return done;
      case ('GET', ['people', final id]):
        final person = byId(id);
        return person == null || _live(person).isEmpty
            ? gone
            : ok(_json(person));
      case ('GET', ['people', final id, 'assets']):
        final person = byId(id);
        if (person == null) return gone;
        return ok({
          'items': [for (final a in _live(person)) _asset(a)],
          if (sendsFaces)
            'faces': [
              for (final a in _live(person))
                {
                  'id': '$a-$id',
                  'asset': a,
                  'box': [0.1, 0.1, 0.2, 0.2],
                },
            ],
          'more': false,
        });
      case ('PATCH', ['people', final id]):
        final person = byId(id);
        if (person == null) return gone;
        if (body['name'] case final String name) person.name = name;
        if (body['hidden'] case final bool hidden) person.hidden = hidden;
        if (body['cover'] case final String cover) person.cover = cover;
        return ok(_json(person));
      case ('POST', ['people', final id, 'join']):
        final into = byId(id), from = byId(body['from'] as String);
        if (into == null || from == null) return gone;
        into.assets.addAll(from.assets);
        if (into.name.isEmpty) into.name = from.name;
        people.remove(from);
        return ok(_json(into));
      case ('POST', ['people', final id, 'not']):
        for (final asset in body['assets'] as List) {
          byId(id)!.assets.remove(asset);
          strangers['$asset-$id'] = asset as String;
        }
        return done;
      case ('GET', ['assets', final asset, 'faces']):
        return ok({
          'items': [
            for (final p in people)
              if (p.assets.contains(asset))
                {
                  'id': '$asset-${p.id}',
                  'box': [0.1, 0.1, 0.2, 0.2],
                  'person': {'id': p.id, 'name': p.name},
                },
            for (final MapEntry(:key, :value) in strangers.entries)
              if (value == asset)
                {
                  'id': key,
                  'box': [0.5, 0.1, 0.2, 0.2],
                  'person': null,
                },
          ],
        });
      case ('PUT', ['faces', final face, 'person']):
        final asset = strangers[face] ?? face.split('-').first;
        for (final p in people) {
          if (face == '$asset-${p.id}') p.assets.remove(asset);
        }
        strangers.remove(face);
        if (body['name'] case final String name) {
          add('new$name', name, [asset]);
        } else if (body['person'] case final String id) {
          byId(id)!.assets.add(asset);
        } else {
          strangers[face] = asset;
        }
        return ok(<String, dynamic>{});
    }
    return null;
  }
}
