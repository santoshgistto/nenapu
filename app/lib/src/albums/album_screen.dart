import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;

import '../auth/auth_controller.dart';
import '../favorites/favorite_button.dart';
import '../library/asset.dart';
import '../library/asset_tile.dart';
import '../library/selection.dart';
import '../library/tile_size.dart';
import '../router.dart';
import '../trash/delete_button.dart';
import '../trash/trash.dart';
import 'add_to_album.dart';
import 'album.dart';
import 'album_dialogs.dart';
import 'album_repository.dart';
import 'albums_controller.dart';
import 'photo_picker.dart';

/// One album: its photos, and the ways to add to and remove from it.
class AlbumScreen extends ConsumerStatefulWidget {
  const AlbumScreen({super.key, required this.albumId});

  final String albumId;

  @override
  ConsumerState<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends ConsumerState<AlbumScreen> {
  Album? _album;
  List<Asset>? _assets;
  bool _missing = false;
  final _selection = Selection();

  AlbumRepository get _repo => ref.read(albumRepositoryProvider);

  @override
  void initState() {
    super.initState();
    // What is already known is shown while the server is asked.
    for (final album in ref.read(albumsControllerProvider).value ?? <Album>[]) {
      if (album.id == widget.albumId) _album = album;
    }
    _assets = ref.read(albumContentsProvider)[widget.albumId];
    _load();
  }

  Future<void> _load() async {
    final before = ref.read(deletedPhotosProvider);
    try {
      final reading = (_repo.get(widget.albumId), _repo.assets(widget.albumId));
      await Future.wait([reading.$1, reading.$2]);
      final album = await reading.$1;
      final assets = await reading.$2;
      if (!mounted) return;
      setState(() => _album = album);
      // Deleted while the album was being read.
      final gone = ref.read(deletedPhotosProvider).difference(before);
      _show([
        for (final asset in assets)
          if (!gone.contains(asset.id)) asset,
      ]);
    } on Object catch (error) {
      if (!mounted) return;
      final gone = error is ClientException && error.statusCode == 404;
      if (_assets != null && !gone) {
        showNotice(context, "Couldn't refresh this album.");
        return;
      }
      ref.read(albumContentsProvider).remove(widget.albumId);
      setState(() => _missing = true);
    }
  }

  void _show(List<Asset> assets) {
    ref.read(albumContentsProvider)[widget.albumId] = assets;
    setState(() => _assets = assets);
  }

  Future<void> _reloadAssets() async {
    final assets = await _repo.assets(widget.albumId);
    if (mounted) _show(assets);
    // The cover may have changed; let the Albums tab catch up.
    ref.read(albumsControllerProvider.notifier).refresh().ignore();
  }

  Future<void> _addPhotos() async {
    final current = {...?_assets?.map((a) => a.id)};
    final chosen = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => PhotoPicker(alreadyIn: current),
      ),
    );
    if (chosen == null || chosen.isEmpty) return;
    try {
      await _repo.add(widget.albumId, chosen);
      await _reloadAssets();
    } on Object {
      if (mounted) showNotice(context, "Couldn't add the photos. Try again.");
    }
  }

  Future<void> _removeChosen() async {
    try {
      for (final id in _selection.idsIn(_assets ?? const [])) {
        await _repo.remove(widget.albumId, id);
      }
      _selection.clear();
      await _reloadAssets();
    } on Object {
      if (mounted) {
        showNotice(context, "Couldn't remove the photos. Try again.");
      }
    }
  }

  Future<void> _act(_AlbumAction action) async {
    final album = _album;
    if (album == null) return;
    final albums = ref.read(albumsControllerProvider.notifier);
    try {
      switch (action) {
        case _AlbumAction.rename:
          final name = await askAlbumName(
            context,
            title: 'Rename album',
            confirm: 'Rename',
            initial: album.name,
          );
          if (name == null || name == album.name) return;
          final renamed = await albums.rename(album.id, name);
          if (mounted) setState(() => _album = renamed);
        case _AlbumAction.delete:
          final confirmed = await askToConfirm(
            context,
            message: 'Delete this album? Its photos stay in your library.',
            confirm: 'Delete',
          );
          if (!confirmed) return;
          await albums.delete(album.id);
          if (mounted) context.go(Routes.albums);
      }
    } on Object {
      if (mounted) {
        showNotice(context, "Couldn't change the album. Try again.");
      }
    }
  }

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(deletedPhotosProvider, (_, deleted) {
      if (_assets case final assets?) {
        _show([
          for (final asset in assets)
            if (!deleted.contains(asset.id)) asset,
        ]);
      }
      _load();
    });
    return ListenableBuilder(
      listenable: _selection,
      builder: (context, _) =>
          SelectionScope(selection: _selection, child: _screen(context)),
    );
  }

  Widget _screen(BuildContext context) {
    final assets = _assets;
    final client = ref.watch(nenapuClientProvider);
    final small = ref.watch(smallTilesProvider).value ?? false;
    final grid = photoGrid(context, small: small);
    _selection.keepOnly(assets ?? const []);

    return Scaffold(
      appBar: _selection.isActive
          ? SelectionBar(
              selection: _selection,
              actions: [
                FavoriteButton(
                  selection: _selection,
                  assets: assets ?? const [],
                ),
                AddToAlbumButton(
                  selection: _selection,
                  assets: assets ?? const [],
                ),
                IconButton(
                  tooltip: 'Remove from album',
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: _removeChosen,
                ),
                DeleteButton(selection: _selection, assets: assets ?? const []),
              ],
            )
          : AppBar(
              title: Text(_album?.name ?? ''),
              actions: [
                if (assets != null) ...[
                  const TileSizeButton(),
                  IconButton(
                    tooltip: 'Add photos',
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    onPressed: _addPhotos,
                  ),
                ],
                if (_album != null && !_missing)
                  PopupMenuButton<_AlbumAction>(
                    tooltip: 'Album options',
                    onSelected: _act,
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: _AlbumAction.rename,
                        child: Text('Rename'),
                      ),
                      PopupMenuItem(
                        value: _AlbumAction.delete,
                        child: Text('Delete'),
                      ),
                    ],
                  ),
              ],
            ),
      body: _missing
          ? const MessagePage(
              message: Message(title: "This album isn't available any more."),
            )
          : assets == null || client == null
          ? _Loading(grid: grid)
          : assets.isEmpty
          ? MessagePage(
              message: Message(
                icon: Icons.photo_album_outlined,
                title: 'This album is empty',
                action: FilledButton(
                  onPressed: _addPhotos,
                  child: const Text('Add photos'),
                ),
              ),
            )
          : GridView.builder(
              padding: photoPadding(context),
              gridDelegate: grid,
              itemCount: assets.length,
              itemBuilder: (context, index) {
                final asset = assets[index];
                return KeyedSubtree(
                  key: ValueKey('album-tile-${asset.id}'),
                  child: AssetTile(
                    asset: asset,
                    client: client,
                    source: AssetSource(
                      name: 'album ${widget.albumId}',
                      assets: assets,
                    ),
                    selection: _selection,
                  ),
                );
              },
            ),
    );
  }
}

enum _AlbumAction { rename, delete }

/// Empty tiles where the photos will be.
class _Loading extends StatelessWidget {
  const _Loading({required this.grid});

  final SliverGridDelegateWithFixedCrossAxisCount grid;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return Semantics(
      label: 'Loading photos',
      child: GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: photoPadding(context),
        gridDelegate: grid,
        itemCount: grid.crossAxisCount * 4,
        itemBuilder: (context, index) => ColoredBox(color: color),
      ),
    );
  }
}
