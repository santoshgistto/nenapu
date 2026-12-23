import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../library/asset.dart';
import '../library/asset_picture.dart';
import '../router.dart';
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
    _load();
  }

  Future<void> _load() async {
    try {
      final album = await _repo.get(widget.albumId);
      final assets = await _repo.assets(widget.albumId);
      if (!mounted) return;
      setState(() {
        _album = album;
        _assets = assets;
      });
    } on Object {
      if (mounted) setState(() => _missing = true);
    }
  }

  Future<void> _reloadAssets() async {
    final assets = await _repo.assets(widget.albumId);
    if (mounted) setState(() => _assets = assets);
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
          ? const Center(child: CircularProgressIndicator())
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
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount:
                    MediaQuery.orientationOf(context) == Orientation.landscape
                    ? 5
                    : 3,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
              ),
              itemCount: assets.length,
              itemBuilder: (context, index) {
                final asset = assets[index];
                return GestureDetector(
                  key: ValueKey('album-tile-${asset.id}'),
                  onTap: () => context.push(Routes.asset(asset.id)),
                  onLongPress: () => _offerRemove(asset),
                  child: AssetPicture(client: client, asset: asset),
                );
              },
            ),
    );
  }
}
