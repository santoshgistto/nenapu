import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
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
  /// Only what was taken before then; null for everything.
  DateTime? get before => null;

  static const _perPage = 200;

  /// The most the server returns at once.
  static const _maxPerPage = 1000;

  /// Pages of [_perPage] loaded so far.
  int _page = 1;
  Future<void>? _loadingMore;

  /// For each reading under way, what was deleted since it began. The
  /// answer may still have it.
  final _goneSince = <Set<String>>{};

  @override
  Future<TimelineState> build() => _firstPage();

  Future<TimelineState> _firstPage() async {
    final page = await ref
        .watch(assetRepositoryProvider)
        .list(perPage: _perPage, before: before);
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
    final next = _page + 1;
    final gone = <String>{};
    _goneSince.add(gone);
    final AssetPage page;
    try {
      page = await ref
          .read(assetRepositoryProvider)
          .list(page: next, perPage: _perPage, before: before);
    } finally {
      _goneSince.remove(gone);
    }
    // A refresh may have finished in the meantime.
    if (next > _page) _page = next;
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
            if (!known.contains(asset.id) && !gone.contains(asset.id)) asset,
        ],
        hasMore: page.hasMore,
      ),
    );
    if (gone.isNotEmpty) _stepBack();
  }

  /// Photos on the server move up when some are deleted, so the next page
  /// starts among what used to be the last one.
  void _stepBack() {
    final whole = (state.value?.assets.length ?? 0) ~/ _perPage;
    if (whole < _page) _page = whole;
  }

  /// Adds a photo that was just stored on the server, in its place,
  /// without reloading. One that belongs after everything loaded so far
  /// is left for the page that will bring it.
  void insert(Asset asset) {
    for (final gone in _goneSince) {
      gone.remove(asset.id);
    }
    final current = state.value;
    if (current == null || current.assets.any((a) => a.id == asset.id)) return;
    final end = before;
    if (end != null && !asset.sortDate.isBefore(end)) return;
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

  /// Drops assets that have been deleted, without reloading.
  void remove(Set<String> assetIds) {
    for (final gone in _goneSince) {
      gone.addAll(assetIds);
    }
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      TimelineState(
        assets: [
          for (final asset in current.assets)
            if (!assetIds.contains(asset.id)) asset,
        ],
        hasMore: current.hasMore,
      ),
    );
    _stepBack();
    // Scrolling asks for more, but there may be nothing left to scroll.
    if (state.requireValue.assets.length < _perPage ~/ 2) loadMore().ignore();
  }

  /// Reads everything loaded so far again, so that nothing the user has
  /// scrolled past disappears. Returns false, and keeps what was there,
  /// when the server cannot be asked.
  Future<bool> refresh() async {
    if (state.value == null) {
      state = await AsyncValue.guard(_firstPage);
      return !state.hasError;
    }
    final gone = <String>{};
    try {
      await _loadingMore;
      _goneSince.add(gone);
      // At least the first page, and everything there is now.
      final loaded = (state.value!.assets.length / _perPage).ceil();
      final wanted = math.max(1, math.max(_page, loaded)) * _perPage;
      final perPage = wanted < _maxPerPage ? wanted : _maxPerPage;
      final pages = (wanted / perPage).ceil();
      final assets = <String, Asset>{};
      var hasMore = true;
      for (var page = 1; page <= pages && hasMore; page++) {
        final result = await ref
            .read(assetRepositoryProvider)
            .list(page: page, perPage: perPage, before: before);
        for (final asset in result.items) {
          if (!gone.contains(asset.id)) assets[asset.id] = asset;
        }
        hasMore = result.hasMore;
      }
      if (!ref.mounted) return false;
      _page = pages * perPage ~/ _perPage;
      state = AsyncData(
        TimelineState(assets: assets.values.toList(), hasMore: hasMore),
      );
      if (gone.isNotEmpty) _stepBack();
      return true;
    } on Object {
      return false;
    } finally {
      _goneSince.remove(gone);
    }
  }
}

/// The library from some moment back, for looking at old photos without
/// loading all the newer ones. Forgotten when it leaves the screen.
final pastTimelineProvider = AsyncNotifierProvider.autoDispose
    .family<PastTimeline, TimelineState, DateTime>(
      PastTimeline.new,
      retry: (_, _) => null,
    );

class PastTimeline extends TimelineController {
  PastTimeline(this.before);

  @override
  final DateTime before;
}

/// Where Photos has jumped to; null at the newest.
final timelineJumpProvider = NotifierProvider<TimelineJump, DateTime?>(
  TimelineJump.new,
);

class TimelineJump extends Notifier<DateTime?> {
  @override
  DateTime? build() {
    // Another account starts at its newest.
    ref.watch(nenapuClientProvider);
    return null;
  }

  void to(DateTime? before) => state = before;
}

/// The lists that show a change to the library: the whole one, and the
/// old photos that are on screen.
final openTimelinesProvider = Provider<List<TimelineController> Function()>(
  (ref) => () {
    final jump = ref.read(timelineJumpProvider);
    return [
      ref.read(timelineControllerProvider.notifier),
      if (jump != null) ref.read(pastTimelineProvider(jump).notifier),
    ];
  },
);
