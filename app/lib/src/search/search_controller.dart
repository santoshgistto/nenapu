import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:pocketbase/pocketbase.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../backup/backup_controller.dart';
import '../backup/backup_settings.dart';
import '../indexing/index_platform.dart' as platform;
import '../library/asset.dart';
import '../trash/trash.dart';
import 'search_model_source.dart';

final searchModelSourceProvider = Provider<SearchModelSource>(
  (ref) => platform.createSearchModelSource(),
);

/// Bytes as whole megabytes, for showing a download's size.
int searchMegabytes(int bytes) => (bytes / 1000000).round();

sealed class SearchState {
  const SearchState();
}

/// Nothing has been searched for yet.
class SearchIdle extends SearchState {
  const SearchIdle();
}

/// The search model is not on the phone; the user decides whether to
/// download it.
class SearchNeedsModel extends SearchState {
  const SearchNeedsModel({required this.bytes, required this.canDownload});

  final int bytes;

  /// False while the download has to wait for Wi-Fi.
  final bool canDownload;
}

class SearchDownloading extends SearchState {
  const SearchDownloading({required this.received, required this.bytes});

  final int received;
  final int bytes;
}

/// Loading the model or waiting for the server.
class SearchBusy extends SearchState {
  const SearchBusy();
}

class SearchResults extends SearchState {
  const SearchResults(this.assets);

  /// Best match first.
  final List<Asset> assets;
}

/// The account has no indexed photos, so there is nothing to search.
class SearchNothingIndexed extends SearchState {
  const SearchNothingIndexed();
}

class SearchNoMatches extends SearchState {
  const SearchNoMatches();
}

class SearchFailed extends SearchState {
  const SearchFailed(this.message);

  final String message;
}

/// Lives as long as the search screen is open; closing the screen
/// frees the model.
final searchControllerProvider =
    NotifierProvider.autoDispose<SearchController, SearchState>(
      SearchController.new,
    );

/// Turns typed text into a vector on the phone and asks the server
/// which photos are closest to it.
class SearchController extends Notifier<SearchState> {
  Embedder? _embedder;
  String _query = '';

  /// Whether the user has agreed to the download.
  bool _agreed = false;

  /// Counts searches, so an answer to an old one is dropped.
  int _latest = 0;

  /// What the search on screen found, and what was deleted before it.
  List<Asset>? _found;
  Set<String> _deletedBefore = const {};

  SearchState _shown(List<Asset> found) {
    final deleted = ref.read(deletedPhotosProvider).difference(_deletedBefore);
    final left = [
      for (final asset in found)
        if (!deleted.contains(asset.id)) asset,
    ];
    return left.isEmpty ? const SearchNoMatches() : SearchResults(left);
  }

  @override
  SearchState build() {
    ref
      ..onDispose(() => _embedder?.close().ignore())
      // Wi-Fi coming or going changes whether the download is offered.
      ..listen(networkControllerProvider, (_, _) {
        if (state is SearchNeedsModel) _run();
      })
      ..listen(deletedPhotosProvider, (_, _) {
        final found = _found;
        if (found != null) state = _shown(found);
      });
    return const SearchIdle();
  }

  /// Searches for [query]. Blank text clears the screen.
  Future<void> submit(String query) {
    _query = query.trim();
    return _run();
  }

  /// The user agreed to download the search model.
  Future<void> download() {
    _agreed = true;
    return _run();
  }

  /// Runs the last search again.
  Future<void> retry() => _run();

  Future<void> _run() async {
    final run = ++_latest;
    bool current() => ref.mounted && run == _latest;
    void show(SearchState next) {
      if (current()) state = next;
    }

    _found = null;
    if (_query.isEmpty) return show(const SearchIdle());
    try {
      final embedder = await _ready(show, current);
      if (embedder == null || !current()) return;
      show(const SearchBusy());
      _deletedBefore = ref.read(deletedPhotosProvider);
      final result = await _search(embedder);
      if (!current()) return;
      if (result is SearchResults) {
        _found = result.assets;
        show(_shown(result.assets));
      } else {
        show(result);
      }
    } on Unauthorized {
      show(const SearchFailed('Sign in again to search.'));
    } on ModelCheckFailed {
      show(const SearchFailed('The downloaded model was damaged. Try again.'));
    } on ModelDownloadFailed {
      show(
        const SearchFailed(
          'The search model could not be downloaded. Try again.',
        ),
      );
    } on ClientException {
      show(const SearchFailed('The server could not search. Try again.'));
    } on Object catch (e) {
      // Shown as it is: on a phone there is no log to look at.
      show(SearchFailed('Search stopped: $e'));
    }
  }

  /// The loaded model, or null after showing why it is not loaded yet.
  Future<Embedder?> _ready(
    void Function(SearchState) show,
    bool Function() current,
  ) async {
    final loaded = _embedder;
    if (loaded != null) return loaded;

    final models = ref.read(searchModelSourceProvider);
    final bytes = models.downloadBytes;
    final downloaded = await models.downloaded();
    if (!current()) return null;
    if (!downloaded) {
      final backup = await ref.read(backupSettingsProvider.future);
      if (!current()) return null;
      final canDownload =
          !backup.wifiOnly || ref.read(networkControllerProvider);
      if (!_agreed || !canDownload) {
        show(SearchNeedsModel(bytes: bytes, canDownload: canDownload));
        return null;
      }
    }

    show(
      downloaded
          ? const SearchBusy()
          : SearchDownloading(received: 0, bytes: bytes),
    );
    final embedder = await models.load(
      onProgress: (received, total) {
        final shown = state;
        // One update per megabyte is plenty for a progress line.
        if (shown is SearchDownloading &&
            received ~/ 1000000 != shown.received ~/ 1000000) {
          show(SearchDownloading(received: received, bytes: bytes));
        }
      },
    );
    if (!ref.mounted) {
      embedder.close().ignore();
      return null;
    }
    return _embedder = embedder;
  }

  Future<SearchState> _search(Embedder embedder) async {
    final client = ref.read(nenapuClientProvider);
    if (client == null) throw const Unauthorized();

    final vector = await embedder.text(_query);
    final answer = await client.guard(
      () => client.pb.send<Map<String, dynamic>>(
        '/api/nenapu/search',
        method: 'POST',
        body: {
          'model_id': ModelCatalog.modelId,
          'vector': encodeVector(vector),
        },
      ),
    );
    if ((answer['indexed'] as num? ?? 0) == 0) {
      return const SearchNothingIndexed();
    }
    final ids = [
      for (final item in answer['items'] as List? ?? const [])
        (item as Map)['asset'] as String,
    ];
    if (ids.isEmpty) return const SearchNoMatches();

    // The server answers with ids; fetch the photos they stand for.
    final records = await client.guard(
      () => client.pb
          .collection('assets')
          .getList(
            perPage: ids.length,
            skipTotal: true,
            filter: ids
                .map((id) => client.pb.filter('id = {:id}', {'id': id}))
                .join(' || '),
          ),
    );
    final byId = {for (final r in records.items) r.id: Asset.fromRecord(r)};
    // Server order, leaving out any deleted since they were indexed.
    final assets = [for (final id in ids) ?byId[id]];
    return assets.isEmpty ? const SearchNoMatches() : SearchResults(assets);
  }
}
