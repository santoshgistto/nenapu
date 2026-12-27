import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nenapu/src/version/version.dart';

/// A scripted stand-in for a Nenapu server.
class FakeServer {
  FakeServer({
    this.reachable = true,
    this.isNenapu = true,
    this.email = 'a@example.com',
    this.password = 'correct-password',
  });

  bool reachable;

  /// When set, only requests with this scheme are answered; the other
  /// fails the way a TLS handshake against a plain-http server does.
  String? onlyScheme;
  bool isNenapu;
  String email;
  String password;

  /// When set, requests it matches are not answered until [release].
  bool Function(http.Request request)? hold;
  Completer<void>? _held;

  /// Answers the requests kept back by [hold], and keeps back no more.
  void release() {
    hold = null;
    _held?.complete();
    _held = null;
  }

  /// When set, every authenticated request is answered with 401.
  bool sessionExpired = false;

  /// Which apps the server fits; see Fitting.
  int serverFit = fit;

  /// The token that renewing a session gives, if another one.
  String? renewedToken;

  final requests = <http.Request>[];

  /// Asset records, as the server would return them, newest first.
  final assets = <Map<String, dynamic>>[];

  /// Albums and their contents, as the server would store them.
  final albums = <Map<String, dynamic>>[];
  final albumAssets = <Map<String, dynamic>>[];

  /// Vectors stored through the embeddings collection.
  final embeddings = <Map<String, dynamic>>[];

  /// What search answers with: asset ids, best first.
  List<String> searchResults = [];

  /// How many photos search says it covered.
  int searchIndexed = 0;

  /// When set, search answers with a server error.
  bool searchFails = false;

  /// The bodies of the search requests received.
  final searches = <Map<String, dynamic>>[];

  /// Asset ids whose vector the server refuses to store.
  final rejectVectorFor = <String>{};

  /// Bytes served for the search-index rendition, by asset id. An
  /// asset without an entry answers 404 for that rendition.
  final indexThumbs = <String, List<int>>{};

  /// Asset ids whose search-index rendition was requested, in order.
  final indexThumbRequests = <String>[];

  /// Whether this server is new enough to group people.
  bool knowsPeople = true;

  /// The routes about people, when a test needs them (see FakePeople).
  Future<http.Response?> Function(http.Request request)? peopleRoutes;

  /// What phones sent about faces, by asset id.
  final faces = <String, List<dynamic>>{};

  /// The photos sent to be grouped for a test report, and whether this
  /// server is new enough for that.
  List<dynamic>? triedFaces;
  bool knowsTrying = true;

  /// How often all face data was deleted, and whether that fails.
  int faceDeletions = 0;
  void Function()? onFacesDeleted;
  bool refusesFaceDeletion = false;

  /// Whether this server is new enough to have favorites.
  bool knowsFavorites = true;

  /// Whether this server is new enough to have a trash, and what is in
  /// it, last deleted first.
  bool knowsTrash = true;
  final trash = <Map<String, dynamic>>[];

  /// When set, changes to the trash are answered with a server error once
  /// this many have been made.
  int? trashFailsAfter;

  /// How many one request deletes for good before it runs out of time.
  int deletesAtOnce = 500;

  void _putBack(Map<String, dynamic> asset) {
    asset.remove('trashed_at');
    final at = assets.indexWhere((a) => _when(a).compareTo(_when(asset)) < 0);
    assets.insert(at < 0 ? assets.length : at, asset);
  }

  /// The routes of the trash. Returns null for other paths.
  http.Response? _trashRoutes(http.Request request) {
    const base = '/api/nenapu/trash';
    final path = request.url.path;
    if (!path.startsWith(base) || !knowsTrash) return null;
    if (request.method == 'GET') {
      final query = request.url.queryParameters;
      final start = (int.parse(query['page'] ?? '1') - 1) * 200;
      return _json(200, {
        'items': query['summary'] != null
            ? <Object>[]
            : trash.skip(start).take(200).toList(),
        'more': trash.length > start + 200,
        'total': trash.length,
        'bytes': trash.length * 4000000,
        'days': 30,
        'until': trash.isEmpty
            ? ''
            : trash
                  .map((a) => a['trashed_at'] as String)
                  .reduce((a, b) => a.compareTo(b) > 0 ? a : b),
      });
    }
    if (trashFailsAfter case final left?) {
      if (left == 0) return _json(500, {'status': 500, 'message': ''});
      trashFailsAfter = left - 1;
    }
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final ids = (body['assets'] as List? ?? const []).cast<String>();
    if (ids.length > 500) return _json(400, {'status': 400, 'message': ''});
    bool named(Map<String, dynamic> a) => body['all'] == true
        ? (a['trashed_at'] as String).compareTo(body['until'] as String) <= 0
        : ids.contains(a['id']);
    final from = path == base ? assets : trash;
    final chosen = from.where(named).take(deletesAtOnce).toList();
    from.removeWhere(chosen.contains);
    switch (path.substring(base.length)) {
      case '':
        for (final asset in chosen) {
          trash.insert(0, {...asset, 'trashed_at': _stamp(now)});
        }
      case '/restore':
        chosen.forEach(_putBack);
      case '/delete':
        return _json(200, {'deleted': chosen.length, 'more': trash.any(named)});
    }
    return _json(200, {
      'changed': [for (final asset in chosen) asset['id']],
    });
  }

  static String _stamp(DateTime at) =>
      at.toUtc().toIso8601String().replaceFirst('T', ' ');

  /// Whether this server is new enough for memories, the cards it would
  /// answer with, and the days that were sent away, by id.
  bool knowsMemories = true;
  final memories = <Map<String, dynamic>>[];
  final hiddenMemories = <String, String>{};
  bool refusesHiding = false;

  /// Adds a card with photos of the library.
  void addMemory(
    String kind,
    String from,
    List<String> ids, {
    String? to,
    String? cover,
    ({String id, String name})? person,
  }) => memories.add({
    'kind': kind,
    'from': from,
    'to': to ?? from,
    'person': person == null ? null : {'id': person.id, 'name': person.name},
    'total': ids.length,
    'cover': cover ?? ids.first,
    'ids': ids,
  });

  http.Response? _memoryRoutes(http.Request request) {
    const base = '/api/nenapu/memories';
    final path = request.url.path;
    if (!path.startsWith(base) || !knowsMemories) return null;
    if (request.method == 'GET') {
      return _json(200, {
        'items': [
          for (final memory in memories)
            if (!hiddenMemories.containsValue(
              (memory['person'] as Map?)?['id'] ?? memory['from'],
            ))
              {
                ...memory,
                'assets': [
                  for (final id in memory['ids'] as List) ?_assetById('$id'),
                ],
              },
        ],
      });
    }
    if (refusesHiding) return _json(500, {'status': 500, 'message': ''});
    if (request.method == 'DELETE') {
      hiddenMemories.remove(request.url.pathSegments.last);
      return http.Response('', 204);
    }
    final id = 'hidden${_nextId++}';
    final sent = jsonDecode(request.body) as Map;
    hiddenMemories[id] = (sent['person'] ?? sent['from']) as String;
    return _json(200, {'id': id});
  }

  /// When set, changes to a photo are answered with a server error.
  bool refusesChanges = false;

  /// Whether nobody has set this server up yet, and the code for it.
  bool needsSetup = false;
  String setupCode = 'K7M4QX2P';

  /// Whether this server is new enough to know about setting up. An older
  /// one answers unknown addresses with the gallery's page.
  bool knowsSetup = true;

  /// When set, setting up is refused with this code.
  (int, String)? refusesSetup;

  /// What the server was set up with.
  Map<String, dynamic>? setUpWith;

  /// Marks on the account that signs in.
  bool admin = false;
  bool mustChangePassword = false;
  bool turnedOff = false;
  String name = '';

  Map<String, dynamic> get accountRecord => {
    'id': userId,
    'collectionId': '_pb_users_auth_',
    'collectionName': 'users',
    'email': email,
    'name': name,
    'admin': admin,
    'disabled': turnedOff,
    'must_change_password': mustChangePassword,
  };

  /// The accounts an admin sees, and the server's name.
  final accounts = <Map<String, dynamic>>[];
  String serverName = 'Home photos';

  /// Adds an account directly, as if it had been made earlier.
  Map<String, dynamic> addAccount(
    String id,
    String name, {
    bool admin = false,
    bool disabled = false,
    int photos = 0,
    int bytes = 0,
  }) {
    final account = <String, dynamic>{
      'id': id,
      'name': name,
      'email': '${name.toLowerCase()}@example.com',
      'admin': admin,
      'disabled': disabled,
      'created': '2026-12-20 08:00:00.000Z',
      'photos': photos,
      'bytes': bytes,
    };
    accounts.add(account);
    return account;
  }

  /// The routes for admins. Returns null for other paths.
  http.Response? _adminRoutes(http.Request request) {
    final path = request.url.path;
    const base = '/api/nenapu/admin/';
    if (!path.startsWith(base)) return null;
    if (!admin) return _json(403, {'status': 403, 'message': ''});
    final body = request.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(request.body) as Map<String, dynamic>;
    http.Response refuse(int status, String code) =>
        _json(status, {'code': code});

    final parts = path.substring(base.length).split('/');
    if (parts.first == 'server') {
      serverName = body['name'] as String;
      return _json(200, {'name': serverName});
    }
    if (parts.length == 1) {
      if (request.method == 'GET') return _json(200, {'items': accounts});
      if (accounts.any((a) => a['email'] == body['email'])) {
        return refuse(409, 'email_in_use');
      }
      final made = addAccount('acc${_nextId++}', body['name'] as String);
      made['email'] = body['email'];
      return _json(200, {'account': made, 'password': 'TEMP2345WXYZ'});
    }
    final account = accounts.where((a) => a['id'] == parts[1]).firstOrNull;
    if (account == null) return refuse(404, 'not_found');
    if (parts.length == 3) return _json(200, {'password': 'TEMP2345WXYZ'});
    if (request.method == 'DELETE') {
      if (account['disabled'] != true) return refuse(409, 'not_turned_off');
      if (account['email'] != body['email']) {
        return refuse(400, 'email_does_not_match');
      }
      accounts.remove(account);
      return http.Response('', 204);
    }
    account.addAll(body);
    return _json(200, {'account': account});
  }

  static const personalSpaceId = 'space1234567890';
  int _nextId = 1;

  /// Adds an album directly, as if it had been created earlier.
  Map<String, dynamic> addAlbum(String name, {String cover = ''}) {
    final album = <String, dynamic>{
      'id': 'alb${_nextId++}',
      'collectionId': 'pbc_albums',
      'collectionName': 'albums',
      'space': personalSpaceId,
      'name': name,
      'cover': cover,
      'created_by': userId,
      'created':
          '2026-12-22 10:00:${(_nextId).toString().padLeft(2, '0')}.000Z',
    };
    albums.add(album);
    return album;
  }

  /// Puts an asset in an album directly.
  void addToAlbum(String albumId, String assetId) {
    albumAssets.add({
      'id': 'aa${_nextId++}',
      'collectionId': 'pbc_album_assets',
      'collectionName': 'album_assets',
      'album': albumId,
      'asset': assetId,
      'created':
          '2026-12-22 11:00:${(_nextId).toString().padLeft(2, '0')}.000Z',
    });
  }

  Map<String, dynamic>? _assetById(String id) {
    for (final a in assets) {
      if (a['id'] == id) return a;
    }
    return null;
  }

  http.Response _list(List<Map<String, dynamic>> items) => _json(200, {
    'page': 1,
    'perPage': 1000,
    'totalItems': items.length,
    'totalPages': 1,
    'items': items,
  });

  /// Albums, their contents and spaces. Returns null for other paths.
  http.Response? _collections(http.Request request) {
    final segments = request.url.pathSegments;
    if (segments.length < 4 ||
        segments[1] != 'collections' ||
        segments[3] != 'records') {
      return null;
    }
    final collection = segments[2];
    final id = segments.length > 4 ? segments[4] : null;
    final query = request.url.queryParameters;
    final filter = query['filter'] ?? '';
    final expand = query['expand'] ?? '';
    final body = request.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(request.body) as Map<String, dynamic>;
    String? filtered(String field) =>
        RegExp('$field = ["\']([^"\']+)["\']').firstMatch(filter)?.group(1);

    if (collection == 'spaces' && request.method == 'GET') {
      return _list([
        {
          'id': personalSpaceId,
          'collectionName': 'spaces',
          'name': 'Personal',
          'kind': 'personal',
          'owner': userId,
        },
      ]);
    }

    if (collection == 'albums') {
      Map<String, dynamic> withCover(Map<String, dynamic> album) {
        final cover = _assetById(album['cover'] as String? ?? '');
        if (!expand.contains('cover') || cover == null) return album;
        return {
          ...album,
          'expand': {'cover': cover},
        };
      }

      if (request.method == 'POST') {
        if (body['space'] != personalSpaceId || body['created_by'] != userId) {
          return _json(400, {
            'status': 400,
            'message': 'Failed to create record.',
          });
        }
        return _json(200, addAlbum(body['name'] as String));
      }
      if (id == null) {
        final sorted = [...albums]
          ..sort(
            (a, b) =>
                (b['created'] as String).compareTo(a['created'] as String),
          );
        return _list(sorted.map(withCover).toList());
      }
      final index = albums.indexWhere((a) => a['id'] == id);
      if (index < 0) {
        return _json(404, {'status': 404, 'message': 'Not found.'});
      }
      if (request.method == 'DELETE') {
        albums.removeAt(index);
        albumAssets.removeWhere((l) => l['album'] == id);
        return http.Response('', 204);
      }
      if (request.method == 'PATCH') {
        albums[index] = {...albums[index], ...body};
      }
      return _json(200, withCover(albums[index]));
    }

    if (collection == 'album_assets') {
      if (request.method == 'POST') {
        final duplicate = albumAssets.any(
          (l) => l['album'] == body['album'] && l['asset'] == body['asset'],
        );
        if (duplicate || _assetById(body['asset'] as String) == null) {
          return _json(400, {
            'status': 400,
            'message': 'Failed to create record.',
          });
        }
        addToAlbum(body['album'] as String, body['asset'] as String);
        return _json(200, albumAssets.last);
      }
      if (request.method == 'DELETE') {
        albumAssets.removeWhere((l) => l['id'] == id);
        return http.Response('', 204);
      }
      final album = filtered('album');
      final asset = filtered('asset');
      final items = albumAssets
          .where((l) => album == null || l['album'] == album)
          .where((l) => asset == null || l['asset'] == asset)
          .where((l) => !trash.any((a) => a['id'] == l['asset']))
          .map((l) {
            final expanded = _assetById(l['asset'] as String);
            if (!expand.contains('asset') || expanded == null) return l;
            return {
              ...l,
              'expand': {'asset': expanded},
            };
          })
          .toList();
      return _list(items);
    }
    return null;
  }

  /// File tokens handed out so far; each new one is different.
  int tokensIssued = 0;

  /// Seconds a newly issued file token stays valid.
  int fileTokenLifetime = 180;

  /// The time file tokens are issued at. Tests move this forward.
  DateTime now = DateTime.utc(2026, 12, 22, 12);

  /// Bytes served for any file request with a current token.
  List<int> fileBytes = const [1, 2, 3];

  String? _currentFileToken;

  static Map<String, dynamic> assetJson(
    String id, {
    String kind = 'photo',
    String takenAt = '2026-12-20 10:30:00.000Z',
    String created = '2026-12-21 08:00:00.000Z',
    String preview = 'preview_abc.jpg',
    int width = 4000,
    int height = 3000,
    double duration = 0,
    double lat = 0,
    double lon = 0,
    bool favorite = false,
    String takenFrom = '',
  }) => {
    'id': id,
    'collectionId': 'pbc_assets',
    'collectionName': 'assets',
    'owner': userId,
    'sha256': id.padRight(64, '0'),
    'kind': kind,
    'taken_at': takenAt,
    'taken_from': takenFrom,
    'width': width,
    'height': height,
    'duration': duration,
    'lat': lat,
    'lon': lon,
    'original': 'original_$id.jpg',
    'preview': preview,
    'index_state': 'pending',
    'favorite': favorite,
    'created': created,
    'updated': created,
  };

  /// When a photo counts as taken.
  static String _when(Map<String, dynamic> asset) {
    final taken = asset['taken_at'] as String;
    return taken.isEmpty ? asset['created'] as String : taken;
  }

  static const token = 'header.eyJleHAiOjQxMDI0NDQ4MDB9.sig';
  static const userId = 'user123456789ab';

  http.Client client() => MockClient(_handle);

  Future<http.Response> _handle(http.Request request) async {
    requests.add(request);
    if (hold?.call(request) ?? false) {
      await (_held ??= Completer<void>()).future;
    }
    if (!reachable) throw const SocketException('Connection refused');
    if (onlyScheme != null && request.url.scheme != onlyScheme) {
      throw const HandshakeException('wrong version number');
    }

    final path = request.url.path;
    final authed = request.headers['Authorization'] == token;

    if (path.startsWith('/api/files/assets/')) {
      final token = request.url.queryParameters['token'];
      if (token == null || token != _currentFileToken) {
        return _json(404, {'status': 404, 'message': 'Not found.'});
      }
      if (request.url.queryParameters['thumb'] == '448x448f') {
        final assetId = request.url.pathSegments[3];
        indexThumbRequests.add(assetId);
        final bytes = indexThumbs[assetId];
        if (bytes == null) {
          return _json(404, {'status': 404, 'message': 'Not found.'});
        }
        return http.Response.bytes(bytes, 200);
      }
      return http.Response.bytes(fileBytes, 200);
    }
    if (path == '/api/health') {
      return _json(200, {'code': 200, 'message': 'API is healthy.'});
    }
    if (!isNenapu) return _json(404, {'status': 404, 'message': 'Not found.'});

    if (path == '/api/nenapu/version') {
      return _json(200, {'fit': serverFit, 'version': '9.8.7'});
    }
    if (path == '/api/collections/users/auth-with-password') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (!needsSetup &&
          body['identity'] == email &&
          body['password'] == password) {
        if (turnedOff) {
          return _json(403, {'status': 403, 'message': 'Not allowed.'});
        }
        return _json(200, {'token': token, 'record': accountRecord});
      }
      return _json(400, {'status': 400, 'message': 'Failed to authenticate.'});
    }
    if (path == '/api/nenapu/setup') {
      if (!knowsSetup) {
        return http.Response(
          '<!DOCTYPE html><html></html>',
          200,
          headers: {'content-type': 'text/html'},
        );
      }
      if (request.method == 'GET') {
        return _json(200, {'needed': needsSetup, 'name': serverName});
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final typed = (body['code'] as String).replaceAll('-', '').toUpperCase();
      final refusal =
          refusesSetup ??
          (!needsSetup
              ? (409, 'already_set_up')
              : typed != setupCode
              ? (403, 'wrong_code')
              : null);
      if (refusal case (final status, final code)) {
        return _json(status, {'code': code});
      }
      setUpWith = body;
      needsSetup = false;
      admin = true;
      email = body['email'] as String;
      password = body['password'] as String;
      name = body['name'] as String;
      return _json(200, {'token': token, 'record': accountRecord});
    }
    if (!authed || sessionExpired) {
      return _json(401, {'status': 401, 'message': 'Unauthorized.'});
    }
    if (_adminRoutes(request) case final answer?) return answer;
    if (_trashRoutes(request) case final answer?) return answer;
    if (_memoryRoutes(request) case final answer?) return answer;
    if (path == '/api/collections/users/auth-refresh') {
      return _json(200, {
        'token': renewedToken ?? token,
        'record': accountRecord,
      });
    }
    if (path == '/api/collections/users/records/$userId') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (body['password'] case final String chosen) {
        if (body['oldPassword'] != password || chosen == password) {
          return _json(400, {
            'status': 400,
            'message': 'Failed to update record.',
            'data': {
              if (body['oldPassword'] != password)
                'oldPassword': {'code': 'validation_invalid_old_password'},
            },
          });
        }
        password = chosen;
        mustChangePassword = false;
      }
      if (body['name'] case final String chosen) name = chosen;
      return _json(200, accountRecord);
    }
    if (path == '/api/nenapu/timeline/months') {
      final offset = int.parse(request.url.queryParameters['offset']!);
      final months = <String, List<Map<String, dynamic>>>{};
      for (final a in assets) {
        final there = DateTime.parse(_when(a)).add(Duration(minutes: offset));
        (months[there.toIso8601String().substring(0, 7)] ??= []).add(a);
      }
      return _json(200, {
        'items': [
          for (final month
              in months.keys.toList()..sort((a, b) => b.compareTo(a)))
            {
              'month': month,
              'count': months[month]!.length,
              'cover': months[month]!.first,
            },
        ],
      });
    }
    if (path == '/api/nenapu/assets/exists') {
      final sha = request.url.queryParameters['sha256'];
      for (final (photos, trashed) in [(assets, false), (trash, true)]) {
        for (final a in photos.where((a) => a['sha256'] == sha)) {
          return _json(200, {
            'exists': true,
            'id': a['id'],
            'trashed': trashed,
          });
        }
      }
      return _json(200, {'exists': false, 'id': ''});
    }
    final collectionResponse = _collections(request);
    if (collectionResponse != null) return collectionResponse;
    if (path == '/api/files/token') {
      tokensIssued++;
      final exp =
          now
              .add(Duration(seconds: fileTokenLifetime))
              .millisecondsSinceEpoch ~/
          1000;
      final payload = base64Url
          .encode(utf8.encode(jsonEncode({'exp': exp, 'n': tokensIssued})))
          .replaceAll('=', '');
      _currentFileToken = 'h.$payload.s';
      return _json(200, {'token': _currentFileToken});
    }
    if (path == '/api/nenapu/search' && request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      searches.add(body);
      if (searchFails) {
        return _json(500, {'status': 500, 'message': 'Could not search.'});
      }
      if (body['model_id'] != 'siglip2-base-p16-224-v1' ||
          (body['vector'] as String? ?? '').length != 4096) {
        return _json(400, {'status': 400, 'message': 'Bad request.'});
      }
      return _json(200, {
        'items': [
          for (final (i, id) in searchResults.indexed)
            {'asset': id, 'score': 0.3 - i * 0.01},
        ],
        'indexed': searchIndexed,
      });
    }
    if (path == '/api/collections/embeddings/records' &&
        request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final asset = _assetById(body['asset'] as String? ?? '');
      Map<String, dynamic> refusal(String field, String code) => {
        'status': 400,
        'message': 'Failed to create record.',
        'data': {
          field: {'code': code, 'message': 'Invalid value.'},
        },
      };
      if (asset == null || rejectVectorFor.contains(asset['id'])) {
        return _json(400, {
          'status': 400,
          'message': 'Failed to create record.',
          'data': <String, dynamic>{},
        });
      }
      if ((body['vector'] as String? ?? '').length != 4096) {
        return _json(400, refusal('vector', 'validation_invalid_vector'));
      }
      if (embeddings.any(
        (e) => e['asset'] == asset['id'] && e['model_id'] == body['model_id'],
      )) {
        return _json(400, refusal('asset', 'validation_not_unique'));
      }
      final record = {
        'id': 'emb${_nextId++}',
        'collectionId': 'pbc_embeddings',
        'collectionName': 'embeddings',
        'asset': asset['id'],
        'model_id': body['model_id'],
        'vector': body['vector'],
        'created': '2026-12-23 11:00:00.000Z',
      };
      embeddings.add(record);
      if (body['model_id'] == 'siglip2-base-p16-224-v1') {
        asset['index_state'] = 'done';
      }
      return _json(200, record);
    }
    if (knowsPeople) {
      if (await peopleRoutes?.call(request) case final answer?) return answer;
    }
    if (path == '/api/nenapu/faces/try' && knowsTrying) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final photos = triedFaces = body['photos'] as List;
      final count = photos.fold(0, (sum, p) => sum + (p as List).length);
      return _json(200, {
        'levels': [
          for (final join in [0.5, 0.55, 0.6, 0.65])
            {
              'join': join,
              'chosen': join == 0.6,
              'people': [
                [for (var i = 1; i < count; i++) i],
              ],
              'waiting': [0],
              'unusable': 0,
              'questions': <Object>[],
            },
        ],
      });
    }
    if (path == '/api/nenapu/faces' && knowsPeople) {
      if (request.method == 'DELETE') {
        if (refusesFaceDeletion) {
          return _json(500, {'status': 500, 'message': ''});
        }
        faceDeletions++;
        onFacesDeleted?.call();
        faces.clear();
        for (final a in assets) {
          a['face_state'] = '';
        }
        return http.Response('', 204);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final asset = _assetById(body['asset'] as String);
      if (asset == null) {
        return _json(404, {'status': 404, 'message': 'Not found.'});
      }
      final found = body['faces'] as List;
      if (body['model_id'] != 'yunet-2026may+sface-2021dec-v1' ||
          found.any((f) => ((f as Map)['vector'] as String).length != 684)) {
        return _json(400, {'status': 400, 'message': 'Bad request.'});
      }
      asset['face_state'] = 'done';
      faces[asset['id'] as String] = found;
      return _json(200, {'stored': found.length});
    }
    if (path == '/api/collections/assets/records' && request.method == 'GET') {
      final page = int.parse(request.url.queryParameters['page'] ?? '1');
      final perPage = int.parse(request.url.queryParameters['perPage'] ?? '30');
      final filter = request.url.queryParameters['filter'] ?? '';
      final state = RegExp('index_state = ["\']([a-z]+)["\']')
          .firstMatch(filter)
          ?.group(1);
      final ids = [
        for (final m in RegExp('id = ["\']([^"\']+)["\']').allMatches(filter))
          m.group(1),
      ];
      final favorites = filter.contains('favorite = true');
      if (favorites && !knowsFavorites) {
        return _json(400, {'status': 400, 'message': 'Invalid filter.'});
      }
      if (filter.contains('face_state') && !knowsPeople) {
        return _json(400, {'status': 400, 'message': 'Invalid filter.'});
      }
      final before = RegExp('taken_at < ["\']([^"\']+)["\']')
          .firstMatch(filter)
          ?.group(1);
      final matching = assets
          .where((a) => before == null || _when(a).compareTo(before) < 0)
          .where((a) => !favorites || a['favorite'] == true)
          .where(
            (a) => !filter.contains('kind = "photo"') || a['kind'] == 'photo',
          )
          .where(
            (a) =>
                !filter.contains('face_state = "done"') ||
                a['face_state'] == 'done',
          )
          .where(
            (a) =>
                !filter.contains('face_state != "done"') ||
                a['face_state'] != 'done',
          )
          .where((a) => state == null || a['index_state'] == state)
          .where((a) => ids.isEmpty || ids.contains(a['id']))
          .toList();
      final start = (page - 1) * perPage;
      final items = matching.skip(start).take(perPage).toList();
      return _json(200, {
        'page': page,
        'perPage': perPage,
        'totalItems': matching.length,
        'totalPages': (matching.length / perPage).ceil(),
        'items': [
          for (final item in items)
            {...item}
              ..removeWhere((key, _) => key == 'favorite' && !knowsFavorites),
        ],
      });
    }
    const recordPrefix = '/api/collections/assets/records/';
    if (path.startsWith(recordPrefix)) {
      final id = path.substring(recordPrefix.length);
      final index = assets.indexWhere((a) => a['id'] == id);
      final trashed = trash.where((a) => a['id'] == id).firstOrNull;
      if (index < 0 && trashed != null && request.method == 'GET') {
        return _json(200, trashed);
      }
      if (index < 0) {
        return _json(404, {'status': 404, 'message': 'Not found.'});
      }
      if (request.method == 'DELETE') {
        final gone = assets.removeAt(index);
        if (knowsTrash) trash.insert(0, {...gone, 'trashed_at': _stamp(now)});
        return http.Response('', 204);
      }
      if (request.method == 'PATCH') {
        if (refusesChanges) {
          return _json(500, {'status': 500, 'message': 'Could not save.'});
        }
        assets[index] = {
          ...assets[index],
          ...jsonDecode(request.body) as Map<String, dynamic>,
          'updated': '2026-12-24 09:00:00.000Z',
        };
      }
      return _json(200, assets[index]);
    }
    return _json(404, {'status': 404, 'message': 'Not found.'});
  }

  http.Response _json(int status, Map<String, dynamic> body) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );
}
