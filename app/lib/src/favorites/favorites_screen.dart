import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../albums/add_to_album.dart';
import '../auth/auth_controller.dart';
import '../library/asset_tile.dart';
import '../library/selection.dart';
import '../library/tile_size.dart';
import '../tab_taps.dart';
import '../trash/delete_button.dart';
import 'favorite_button.dart';
import 'favorites_controller.dart';

/// The Favorites section: every photo marked with a heart.
class FavoritesScreen extends ConsumerStatefulWidget {
  const FavoritesScreen({super.key});

  /// Its place among the sections.
  static const tab = 2;

  @override
  ConsumerState<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends ConsumerState<FavoritesScreen> {
  final _selection = Selection();

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final done = await ref.read(favoritesControllerProvider.notifier).refresh();
    if (done || !mounted) return;
    showNotice(context, "Couldn't refresh your favorites.");
  }

  @override
  Widget build(BuildContext context) {
    scrollToTopOnTabTap(context, ref, FavoritesScreen.tab);
    return ListenableBuilder(
      listenable: _selection,
      builder: (context, _) =>
          SelectionScope(selection: _selection, child: _screen(context)),
    );
  }

  Widget _screen(BuildContext context) {
    final favorites = ref.watch(favoritesControllerProvider);
    final client = ref.watch(nenapuClientProvider);
    final small = ref.watch(smallTilesProvider).value ?? false;
    final assets = favorites.value ?? const [];
    _selection.keepOnly(assets);
    final source = AssetSource(name: 'favorites', assets: assets);

    return Scaffold(
      appBar: _selection.isActive
          ? SelectionBar(
              selection: _selection,
              actions: [
                FavoriteButton(selection: _selection, assets: assets),
                AddToAlbumButton(selection: _selection, assets: assets),
                DeleteButton(selection: _selection, assets: assets),
              ],
            )
          : AppBar(
              title: const Text('Favorites'),
              actions: const [TileSizeButton(), SizedBox(width: 4)],
            ),
      body: switch (favorites) {
        AsyncData() when client != null =>
          assets.isEmpty
              ? const MessagePage(
                  message: Message(
                    art: Napi(NapiPose.favorite),
                    title: 'No favorites yet',
                    body: 'Tap the heart on a photo to keep it here.',
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _refresh,
                  child: GridView.builder(
                    primary: true,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: photoPadding(context),
                    gridDelegate: photoGrid(context, small: small),
                    itemCount: assets.length,
                    itemBuilder: (context, index) => AssetTile(
                      asset: assets[index],
                      client: client,
                      source: source,
                      selection: _selection,
                    ),
                  ),
                ),
        AsyncError() => MessagePage(
          message: Message(
            icon: Icons.cloud_off_outlined,
            title: "Couldn't load your favorites",
            body: 'Check your connection and that your server is on.',
            action: FilledButton(
              onPressed: () => ref.invalidate(favoritesControllerProvider),
              child: const Text('Try again'),
            ),
          ),
        ),
        _ => const NapiLoading(),
      },
    );
  }
}
