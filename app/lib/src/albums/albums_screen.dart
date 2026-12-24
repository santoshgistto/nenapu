import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../backup/backup_screen.dart' show withThousands;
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
        showNotice(context, "Couldn't create the album. Try again.");
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    scrollToTopOnTabTap(context, ref, 1);
    final albums = ref.watch(albumsControllerProvider);
    final client = ref.watch(nenapuClientProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Albums'),
        actions: [
          if (albums.hasValue)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.tonalIcon(
                onPressed: () => _create(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('New album'),
              ),
            ),
        ],
      ),
      body: switch (albums) {
        AsyncData(:final value) when client != null =>
          value.isEmpty
              ? const MessagePage(
                  message: Message(
                    icon: Icons.collections_bookmark_outlined,
                    title: 'No albums yet',
                    body: 'Make an album to keep photos of a trip or a person together.',
                  ),
                )
              : GridView.builder(
                  primary: true,
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 270,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                  ),
                  itemCount: value.length,
                  itemBuilder: (context, index) =>
                      _AlbumCard(album: value[index], client: client),
                ),
        AsyncError() => MessagePage(
          message: Message(
            icon: Icons.cloud_off_outlined,
            title: "Couldn't load your albums",
            body: 'Check your connection and that your server is on.',
            action: FilledButton(
              onPressed: () => ref.invalidate(albumsControllerProvider),
              child: const Text('Try again'),
            ),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _AlbumCard extends ConsumerWidget {
  const _AlbumCard({required this.album, required this.client});

  final Album album;
  final NenapuClient client;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cover = album.cover;
    return AlbumCard(
      name: album.name,
      detail: switch (ref.watch(albumCountProvider(album.id)).value) {
        null => null,
        0 => 'No photos',
        1 => '1 photo',
        final count => '${withThousands(count)} photos',
      },
      picture: cover == null
          ? null
          : AssetPicture(client: client, asset: cover),
      onTap: () => context.push(Routes.album(album.id)),
    );
  }
}
