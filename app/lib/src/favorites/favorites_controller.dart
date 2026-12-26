import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library/asset.dart';
import '../library/asset_repository.dart';
import '../library/timeline.dart';

/// All favorites, newest first. A failure is shown with a "Try again"
/// button, so the provider does not retry on its own.
final favoritesControllerProvider =
    AsyncNotifierProvider<FavoritesController, List<Asset>>(
      FavoritesController.new,
      retry: (_, _) => null,
    );

class FavoritesController extends AsyncNotifier<List<Asset>> {
  @override
  Future<List<Asset>> build() => ref.watch(assetRepositoryProvider).favorites();

  /// For each reading under way, what was deleted since it began.
  final _goneSince = <Set<String>>{};

  /// Puts a photo in or takes it out after its mark has changed.
  void changed(Asset asset) {
    final current = state.value;
    if (current == null || state.isLoading) {
      // What is being loaded may be from before the change.
      ref.invalidateSelf();
      return;
    }
    state = AsyncData(
      [
        for (final other in current)
          if (other.id != asset.id) other,
        if (asset.favorite ?? false) asset,
      ]..sort(newestFirst),
    );
  }

  /// Drops photos that have been deleted.
  void remove(Set<String> assetIds) {
    for (final gone in _goneSince) {
      gone.addAll(assetIds);
    }
    final current = state.value;
    if (current == null) return;
    state = AsyncData([
      for (final asset in current)
        if (!assetIds.contains(asset.id)) asset,
    ]);
  }

  /// Reads them again. Returns false, and keeps what was there, when the
  /// server cannot be asked.
  Future<bool> refresh() async {
    final gone = <String>{};
    _goneSince.add(gone);
    try {
      final favorites = await ref.read(assetRepositoryProvider).favorites();
      if (ref.mounted) {
        state = AsyncData([
          for (final asset in favorites)
            if (!gone.contains(asset.id)) asset,
        ]);
      }
      return true;
    } on Object {
      return false;
    } finally {
      _goneSince.remove(gone);
    }
  }
}

/// The favorites, if they have been opened; nobody else needs telling
/// about a change.
extension OpenFavorites on Ref {
  FavoritesController? get openFavorites =>
      // The replacement this names is not in Riverpod 3.5 yet.
      // ignore: deprecated_member_use
      exists(favoritesControllerProvider)
      ? read(favoritesControllerProvider.notifier)
      : null;
}
