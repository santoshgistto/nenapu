import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../albums/albums_controller.dart';
import '../auth/auth_controller.dart';
import '../backup/backup_screen.dart' show withThousands;
import '../favorites/favorites_controller.dart';
import '../library/asset.dart';
import '../library/timeline_controller.dart';
import '../library/years.dart';
import '../people/people.dart';
import 'trash_repository.dart';

/// The photos deleted here since the app was opened and not brought back,
/// for screens that show photos of their own.
///
/// All of them and not only the last, because a screen that is not being
/// looked at hears of several changes as one. It is a new set with every
/// change, also when photos come back.
final deletedPhotosProvider = NotifierProvider<DeletedPhotos, Set<String>>(
  DeletedPhotos.new,
);

class DeletedPhotos extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    // Another account starts anew.
    ref.watch(nenapuClientProvider);
    return const {};
  }

  void _changed({Set<String> gone = const {}, Set<String> back = const {}}) =>
      state = {...state, ...gone}..removeAll(back);
}

/// How much is in the trash; null on a server that has none.
final trashProvider = AsyncNotifierProvider<Trash, TrashSummary?>(
  Trash.new,
  retry: (_, _) => null,
);

/// Whether deleted photos can be brought back. Not until it is certain,
/// because the answer decides whether to ask first.
final trashOfferedProvider = Provider<bool>(
  (ref) => ref.watch(trashProvider).value != null,
);

/// What came of moving photos to the trash: how many were, and how to
/// bring them back. Null when none were.
///
/// Undo returns whether all are back, or null when somebody else has
/// signed in, who should not hear about them.
typedef Moved = ({int count, Future<bool?> Function() undo});

/// Such as "1 photo" or "1,234 photos".
String photoCount(int count) =>
    count == 1 ? '1 photo' : '${withThousands(count)} photos';

class Trash extends AsyncNotifier<TrashSummary?> {
  @override
  Future<TrashSummary?> build() async {
    // Signed out, there is nothing.
    if (ref.watch(nenapuClientProvider) == null) return null;
    final lifecycle = AppLifecycleListener(onResume: refresh);
    ref.onDispose(lifecycle.dispose);
    return ref.read(trashRepositoryProvider).summary();
  }

  /// Asks again, and keeps what was known when that fails.
  Future<void> refresh() async {
    final client = ref.read(nenapuClientProvider);
    if (client == null) return;
    try {
      final summary = await ref.read(trashRepositoryProvider).summary();
      if (ref.mounted && ref.read(nenapuClientProvider) == client) {
        state = AsyncData(summary);
      }
    } on Object {
      return;
    }
  }

  /// Runs [send] for the ids of [assets], as many at a time as the server
  /// takes, and [after] for each lot. Returns how many went through before
  /// one failed.
  Future<int> _inLots(
    List<Asset> assets,
    Future<void> Function(List<String> ids) send,
    void Function(List<Asset> lot) after,
  ) async {
    final client = ref.read(nenapuClientProvider);
    var done = 0;
    while (done < assets.length) {
      final lot = assets.skip(done).take(TrashRepository.mostAtOnce).toList();
      try {
        await send([for (final asset in lot) asset.id]);
      } on Object {
        break;
      }
      done += lot.length;
      // Somebody else may have signed in meanwhile.
      if (!ref.mounted || ref.read(nenapuClientProvider) != client) break;
      after(lot);
    }
    return done;
  }

  /// Puts photos in the trash, and takes them off every screen.
  Future<Moved?> move(List<Asset> assets) async {
    final client = ref.read(nenapuClientProvider);
    final count = await _inLots(
      assets,
      ref.read(trashRepositoryProvider).move,
      (lot) => removed({for (final asset in lot) asset.id}),
    );
    if (count == 0) return null;
    // All of them, not only what the server says it changed: when an
    // answer was lost, a second try changes nothing.
    var left = assets.take(count).toList();
    return (
      count: count,
      undo: () async {
        if (!ref.mounted || ref.read(nenapuClientProvider) != client) {
          return null;
        }
        left = left.sublist(await restore(left));
        return left.isEmpty;
      },
    );
  }

  /// Brings photos back, here too. Returns how many it did before
  /// something failed.
  Future<int> restore(List<Asset> assets) =>
      _inLots(assets, ref.read(trashRepositoryProvider).restore, _restored);

  /// Deletes photos in the trash for good. Returns how many it did before
  /// something failed.
  Future<int> deleteForGood(List<Asset> assets) async {
    final done = await _inLots(
      assets,
      ref.read(trashRepositoryProvider).delete,
      (_) {},
    );
    refresh().ignore();
    return done;
  }

  /// Deletes everything that [counted] did for good. Returns false when
  /// that did not work for all of it.
  Future<bool> empty(TrashSummary counted) async {
    try {
      await ref.read(trashRepositoryProvider).empty(counted);
      return true;
    } on Object {
      return false;
    } finally {
      if (ref.mounted) await refresh();
    }
  }

  /// Takes photos that left the library off every screen.
  void removed(Set<String> ids) {
    for (final timeline in ref.read(openTimelinesProvider)()) {
      timeline.remove(ids);
    }
    ref.openFavorites?.remove(ids);
    final albums = ref.read(albumContentsProvider);
    for (final id in [...albums.keys]) {
      albums[id] = [
        for (final asset in albums[id]!)
          if (!ids.contains(asset.id)) asset,
      ];
    }
    _changed(gone: ids);
  }

  void _restored(List<Asset> assets) {
    for (final timeline in ref.read(openTimelinesProvider)()) {
      assets.forEach(timeline.insert);
    }
    ref.openFavorites?.refresh().ignore();
    _changed(back: {for (final asset in assets) asset.id});
  }

  void _changed({Set<String> gone = const {}, Set<String> back = const {}}) {
    ref.read(deletedPhotosProvider.notifier)._changed(gone: gone, back: back);
    // Even while there is nobody: a photo that is back brings its people.
    if (ref.read(peopleProvider).value != null) {
      ref.read(peopleChangesProvider.notifier).changed();
    }
    // Their covers and counts, if the albums have been opened.
    // ignore: deprecated_member_use
    if (ref.exists(albumsControllerProvider)) {
      ref.read(albumsControllerProvider.notifier).refresh().ignore();
    }
    ref.invalidate(photoYearsProvider);
    refresh().ignore();
  }
}
