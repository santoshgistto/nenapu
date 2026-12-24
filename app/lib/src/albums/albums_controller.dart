import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library/asset.dart';
import 'album.dart';
import 'album_repository.dart';

/// Failures are shown with a "Try again" button, so no automatic retry.
final albumsControllerProvider =
    AsyncNotifierProvider<AlbumsController, List<Album>>(
      AlbumsController.new,
      retry: (_, _) => null,
    );

/// How many photos an album holds, asked for as its card comes on screen
/// and again whenever the albums change.
final albumCountProvider = FutureProvider.autoDispose.family<int, String>((
  ref,
  albumId,
) {
  ref.watch(albumsControllerProvider);
  return ref.watch(albumRepositoryProvider).count(albumId);
}, retry: (_, _) => null);

/// The photos of each album opened this session, by album id, so that
/// opening one again has something to show while it is read again.
final albumContentsProvider = Provider<Map<String, List<Asset>>>((ref) {
  ref.watch(albumRepositoryProvider);
  return {};
});

/// The list of albums, kept in step with every change made to it.
class AlbumsController extends AsyncNotifier<List<Album>> {
  @override
  Future<List<Album>> build() => ref.watch(albumRepositoryProvider).list();

  AlbumRepository get _repo => ref.read(albumRepositoryProvider);

  Future<Album> create(String name) async {
    final album = await _repo.create(name);
    state = AsyncData([album, ...?state.value]);
    return album;
  }

  Future<Album> rename(String id, String name) async {
    final renamed = await _repo.rename(id, name);
    state = AsyncData([
      for (final album in state.value ?? const <Album>[])
        album.id == id ? renamed : album,
    ]);
    return renamed;
  }

  Future<void> delete(String id) async {
    await _repo.delete(id);
    state = AsyncData([
      for (final album in state.value ?? const <Album>[])
        if (album.id != id) album,
    ]);
  }

  /// Reloads, for when an album's cover may have changed.
  Future<void> refresh() async {
    state = await AsyncValue.guard(_repo.list);
  }
}
