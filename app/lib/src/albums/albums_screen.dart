import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../library/asset_picture.dart';
import '../router.dart';
import '../tab_taps.dart';
import 'album.dart';
import 'album_dialogs.dart';
import 'albums_controller.dart';

/// The Albums tab.
class AlbumsScreen extends ConsumerWidget {
  const AlbumsScreen({super.key});

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final name = await askAlbumName(
      context,
      title: 'New album',
      confirm: 'Create',
    );
    if (name == null) return;
    try {
      await ref.read(albumsControllerProvider.notifier).create(name);
    } on Object {
      if (context.mounted) {
        showMessage(context, "Couldn't create the album. Try again.");
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    scrollToTopOnTabTap(context, ref, 1);
    final albums = ref.watch(albumsControllerProvider);
    final client = ref.watch(nenapuClientProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Albums')),
      floatingActionButton: albums.hasValue
          ? FloatingActionButton.extended(
              onPressed: () => _create(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('New album'),
            )
          : null,
      body: switch (albums) {
        AsyncData(:final value) when client != null =>
          value.isEmpty
              ? const _Notice(
                  icon: Icons.collections_bookmark_outlined,
                  title: 'No albums yet',
                  body: 'Make an album to keep photos of a trip or a person together.',
                )
              : GridView.builder(
                  primary: true,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.8,
                  ),
                  itemCount: value.length,
                  itemBuilder: (context, index) =>
                      _AlbumCard(album: value[index], client: client),
                ),
        AsyncError() => _Notice(
          icon: Icons.cloud_off_outlined,
          title: "Couldn't load your albums",
          body: 'Check your connection and that your server is on.',
          action: FilledButton(
            onPressed: () => ref.invalidate(albumsControllerProvider),
            child: const Text('Try again'),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

enum _AlbumAction { rename, delete }

class _AlbumCard extends ConsumerWidget {
  const _AlbumCard({required this.album, required this.client});

  final Album album;
  final NenapuClient client;

  Future<void> _act(
    BuildContext context,
    WidgetRef ref,
    _AlbumAction action,
  ) async {
    final controller = ref.read(albumsControllerProvider.notifier);
    try {
      switch (action) {
        case _AlbumAction.rename:
          final name = await askAlbumName(
            context,
            title: 'Rename album',
            confirm: 'Rename',
            initial: album.name,
          );
          if (name != null && name != album.name) {
            await controller.rename(album.id, name);
          }
        case _AlbumAction.delete:
          final confirmed = await confirmAction(
            context,
            message: 'Delete this album? Its photos stay in your library.',
            confirm: 'Delete',
          );
          if (confirmed) await controller.delete(album.id);
      }
    } on Object {
      if (context.mounted) {
        showMessage(context, "Couldn't change the album. Try again.");
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cover = album.cover;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => context.push(Routes.album(album.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: cover != null
                  ? AssetPicture(client: client, asset: cover)
                  : ColoredBox(
                      color: theme.colorScheme.surfaceContainerHighest,
                      child: Icon(
                        Icons.photo_album_outlined,
                        size: 40,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text(
                    album.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ),
              PopupMenuButton<_AlbumAction>(
                tooltip: 'Album options',
                onSelected: (action) => _act(context, ref, action),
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
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 24), action!],
          ],
        ),
      ),
    );
  }
}
