import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'asset.dart';
import 'asset_repository.dart';
import 'timeline.dart';

class TimelineState {
  const TimelineState({required this.assets, required this.hasMore});

  /// Everything loaded so far, newest first.
  final List<Asset> assets;

  /// Whether the server holds more than has been loaded.
  final bool hasMore;
}

/// Failures are shown with a "Try again" button, so the provider does
/// not retry on its own.
final timelineControllerProvider =
    AsyncNotifierProvider<TimelineController, TimelineState>(
      TimelineController.new,
      retry: (_, _) => null,
    );

/// Loads the library a page at a time.
class TimelineController extends AsyncNotifier<TimelineState> {
  int _page = 1;
  Future<void>? _loadingMore;

  @override
  Future<TimelineState> build() => _firstPage();

  Future<TimelineState> _firstPage() async {
    final page = await ref.watch(assetRepositoryProvider).list();
    _page = 1;
    return TimelineState(assets: page.items, hasMore: page.hasMore);
  }

  /// Appends the next page. Does nothing when everything is loaded, and
  /// calls that overlap share one request.
  Future<void> loadMore() {
    final current = state.value;
    if (current == null || !current.hasMore) return Future.value();
    return _loadingMore ??= _nextPage(current)
        .whenComplete(() => _loadingMore = null);
  }

  Future<void> _nextPage(TimelineState current) async {
    final page = await ref.read(assetRepositoryProvider).list(page: _page + 1);
    _page++;
    // Photos may have been added or removed while the page was loading.
    current = state.value ?? current;
    // Photos added since the first page shift the later ones along, so a
    // page can start with some that are already here.
    final known = {for (final asset in current.assets) asset.id};
    state = AsyncData(
      TimelineState(
        assets: [
          ...current.assets,
          for (final asset in page.items)
            if (!known.contains(asset.id)) asset,
        ],
        hasMore: page.hasMore,
      ),
    );
  }

  /// Adds a photo that was just stored on the server, in its place,
  /// without reloading. One that belongs after everything loaded so far
  /// is left for the page that will bring it.
  void insert(Asset asset) {
    final current = state.value;
    if (current == null || current.assets.any((a) => a.id == asset.id)) return;
    final at = current.assets.indexWhere((a) => newestFirst(asset, a) <= 0);
    if (at < 0 && current.hasMore) return;
    state = AsyncData(
      TimelineState(
        assets: [...current.assets]
          ..insert(at < 0 ? current.assets.length : at, asset),
        hasMore: current.hasMore,
      ),
    );
  }

  /// Drops an asset that has been deleted, without reloading.
  void remove(String assetId) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      TimelineState(
        assets: [
          for (final asset in current.assets)
            if (asset.id != assetId) asset,
        ],
        hasMore: current.hasMore,
      ),
    );
  }

  /// Reloads from the first page.
  Future<void> refresh() async {
    state = await AsyncValue.guard(_firstPage);
  }
}
