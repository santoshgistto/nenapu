import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../library/asset.dart';
import '../library/selection.dart';
import 'album.dart';
import 'album_dialogs.dart';
import 'album_repository.dart';
import 'albums_controller.dart';

/// Adds the ticked photos to an album the user picks or makes.
class AddToAlbumButton extends ConsumerWidget {
  const AddToAlbumButton({
    super.key,
    required this.selection,
    required this.assets,
  });

  final Selection selection;
  final List<Asset> assets;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final choice = await showModalBottomSheet<_Choice>(
      context: context,
      showDragHandle: true,
      builder: (context) => const _AlbumChooser(),
    );
    if (choice == null || !context.mounted) return;

    String? newName;
    if (choice.album == null) {
      newName = await askAlbumName(
        context,
        title: 'New album',
        confirm: 'Create',
      );
      if (newName == null || !context.mounted) return;
    }
    try {
      final albums = container.read(albumsControllerProvider.notifier);
      final album = choice.album ?? await albums.create(newName!);
      final added = await container
          .read(albumRepositoryProvider)
          .add(album.id, selection.idsIn(assets));
      albums.refresh().ignore();
      selection.clear();
      if (!context.mounted) return;
      showNotice(
        context,
        added == 0
            ? 'Already in ${album.name}'
            : 'Added $added to ${album.name}',
      );
    } on Object {
      if (context.mounted) {
        showNotice(context, "Couldn't add the photos. Try again.");
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: 'Add to album',
    icon: const Icon(Icons.library_add_outlined),
    onPressed: () => _add(context, ref),
  );
}

/// An album, or a new one when [album] is null.
typedef _Choice = ({Album? album});

class _AlbumChooser extends ConsumerWidget {
  const _AlbumChooser();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albums = ref.watch(albumsControllerProvider);
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('New album'),
            onTap: () => Navigator.of(context).pop((album: null)),
          ),
          ...switch (albums) {
            AsyncValue(:final value?) => [
              for (final album in value)
                ListTile(
                  leading: const Icon(Icons.photo_album_outlined),
                  title: Text(album.name),
                  onTap: () => Navigator.of(context).pop((album: album)),
                ),
            ],
            AsyncError() => const [
              ListTile(title: Text("Couldn't load your albums")),
            ],
            _ => const [
              Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
          },
        ],
      ),
    );
  }
}
