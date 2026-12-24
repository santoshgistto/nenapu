import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../library/asset.dart';
import '../library/asset_repository.dart';
import '../library/timeline_controller.dart';
import 'favorites_controller.dart';

/// Whether a photo is a favorite, and as of when.
typedef FavoriteMark = ({bool favorite, DateTime updated});

/// The marks changed since the app was opened, by photo.
///
/// The same photo can be in several lists at once, each loaded at its
/// own time. This says what holds for all of them.
extension FavoriteMarkOf on Map<String, FavoriteMark> {
  /// Null when the server is too old to have favorites.
  bool? of(Asset asset) {
    final loaded = asset.favorite;
    final mark = this[asset.id];
    if (loaded == null || mark == null) return loaded;
    // Loaded after the change, so it may know of a later one.
    return asset.updated.isAfter(mark.updated) ? loaded : mark.favorite;
  }
}

final favoriteMarksProvider =
    NotifierProvider<FavoriteMarks, Map<String, FavoriteMark>>(
      FavoriteMarks.new,
    );

class FavoriteMarks extends Notifier<Map<String, FavoriteMark>> {
  /// Holds until the server has answered, whatever is loaded meanwhile.
  static final _pending = DateTime.utc(9999);

  @override
  Map<String, FavoriteMark> build() {
    // Another account starts anew.
    ref.watch(nenapuClientProvider);
    return const {};
  }

  /// Forgets a photo that has been deleted.
  void forget(String assetId) => ref.openFavorites?.remove(assetId);

  /// Marks or unmarks a photo, on screen at once. Returns false, and
  /// takes it back, when it could not be saved.
  Future<bool> mark(Asset asset, bool favorite) async {
    final before = state[asset.id];
    // A second tap while the first is being saved.
    if (before?.updated == _pending) return true;
    if (state.of(asset) == favorite) return true;
    state = {...state, asset.id: (favorite: favorite, updated: _pending)};
    try {
      final saved = await ref
          .read(assetRepositoryProvider)
          .setFavorite(asset.id, favorite);
      if (!ref.mounted) return true;
      state = {
        ...state,
        asset.id: (favorite: favorite, updated: saved.updated),
      };
      ref.openFavorites?.changed(saved);
      return true;
    } on Object {
      if (!ref.mounted) return false;
      state = {
        for (final MapEntry(:key, :value) in state.entries)
          if (key != asset.id) key: value,
        asset.id: ?before,
      };
      return false;
    }
  }
}

/// Whether to offer favorites. An older server does not have them, which
/// shows in the first photo it sends.
final favoritesOfferedProvider = Provider<bool>((ref) {
  // The gallery in a browser comes with its server.
  if (kIsWeb) return true;
  final first = ref.watch(
    timelineControllerProvider.select(
      (timeline) => timeline.value?.assets.firstOrNull,
    ),
  );
  return first == null || first.favorite != null;
});
