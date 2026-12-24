import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;

import '../auth/auth_controller.dart';
import '../library/asset.dart';
import '../library/asset_tile.dart';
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
    try {
      final reading = (_repo.get(widget.albumId), _repo.assets(widget.albumId));
      await Future.wait([reading.$1, reading.$2]);
      final album = await reading.$1;
      final assets = await reading.$2;
      if (!mounted) return;
      setState(() => _album = album);
      _show(assets);
    } on Object catch (error) {
      if (!mounted) return;
      final gone = error is ClientException && error.statusCode == 404;
      if (_assets != null && !gone) {
        showMessage(context, "Couldn't refresh this album.");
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
      if (mounted) showMessage(context, "Couldn't add the photos. Try again.");
    }
  }

  Future<void> _offerRemove(Asset asset) async {
    final remove = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.remove_circle_outline),
          title: const Text('Remove from album'),
          subtitle: const Text('The photo stays in your library.'),
          onTap: () => Navigator.of(context).pop(true),
        ),
      ),
    );
    if (remove != true) return;
    try {
      await _repo.remove(widget.albumId, asset.id);
      await _reloadAssets();
    } on Object {
      if (mounted) {
        showMessage(context, "Couldn't remove the photo. Try again.");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final assets = _assets;
    final client = ref.watch(nenapuClientProvider);
    final theme = Theme.of(context);
    final columns = MediaQuery.orientationOf(context) == Orientation.landscape
        ? 5
        : 3;

    return Scaffold(
      appBar: AppBar(
        title: Text(_album?.name ?? ''),
        actions: [
          if (assets != null)
            IconButton(
              tooltip: 'Add photos',
              icon: const Icon(Icons.add_photo_alternate_outlined),
              onPressed: _addPhotos,
            ),
        ],
      ),
      body: _missing
          ? const Center(child: Text("This album isn't available any more."))
          : assets == null || client == null
          ? _Loading(columns: columns)
          : assets.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.photo_album_outlined,
                    size: 56,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'This album is empty',
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _addPhotos,
                    child: const Text('Add photos'),
                  ),
                ],
              ),
            )
          : GridView.builder(
              gridDelegate: _gridOf(columns),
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
                    onLongPress: () => _offerRemove(asset),
                    onDeleted: () => _reloadAssets().ignore(),
                  ),
                );
              },
            ),
    );
  }
}

SliverGridDelegate _gridOf(int columns) =>
    SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      mainAxisSpacing: 2,
      crossAxisSpacing: 2,
    );

/// Empty tiles where the photos will be.
class _Loading extends StatelessWidget {
  const _Loading({required this.columns});

  final int columns;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return Semantics(
      label: 'Loading photos',
      child: GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: _gridOf(columns),
        itemCount: columns * 4,
        itemBuilder: (context, index) => ColoredBox(color: color),
      ),
    );
  }
}
