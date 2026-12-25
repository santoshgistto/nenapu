import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../auth/auth_controller.dart';
import '../library/asset_tile.dart';
import '../library/tile_size.dart';
import 'search_controller.dart';

/// Find photos by describing what is in them.
class SearchScreen extends ConsumerWidget {
  const SearchScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(searchControllerProvider);
    final controller = ref.read(searchControllerProvider.notifier);
    final client = ref.watch(nenapuClientProvider);
    final small = ref.watch(smallTilesProvider).value ?? false;

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Describe a photo',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
          ),
          onSubmitted: controller.submit,
        ),
      ),
      body: switch (state) {
        SearchIdle() => const MessagePage(
          message: Message(
            art: Napi(NapiPose.search),
            title: 'Try "beach sunset" or "birthday cake".',
          ),
        ),
        SearchNeedsModel(:final bytes, :final canDownload) => MessagePage(
          message: Message(
            icon: Icons.download_outlined,
            title:
                'Search needs a one-time download of '
                '${searchMegabytes(bytes)} MB.',
            body: canDownload ? null : 'Connect to Wi-Fi to download it.',
            action: FilledButton(
              onPressed: canDownload ? controller.download : null,
              child: const Text('Download'),
            ),
          ),
        ),
        SearchDownloading(:final received, :final bytes) => MessagePage(
          message: Message(
            icon: Icons.download_outlined,
            title:
                'Downloading: ${searchMegabytes(received)} of '
                '${searchMegabytes(bytes)} MB',
            action: LinearProgressIndicator(
              value: bytes == 0 ? null : received / bytes,
            ),
          ),
        ),
        SearchBusy() => const NapiLoading(),
        SearchNothingIndexed() => const MessagePage(
          message: Message(
            art: Napi(NapiPose.search),
            title:
                'Nothing is indexed yet. Turn on the search index in Settings.',
          ),
        ),
        SearchNoMatches() => const MessagePage(
          message: Message(art: Napi(NapiPose.search), title: 'No matches.'),
        ),
        SearchFailed(:final message) => MessagePage(
          message: Message(
            icon: Icons.cloud_off_outlined,
            title: message,
            action: FilledButton(
              onPressed: controller.retry,
              child: const Text('Try again'),
            ),
          ),
        ),
        SearchResults(:final assets) =>
          client == null
              ? const SizedBox.shrink()
              : GridView.builder(
                  padding: photoPadding(context),
                  gridDelegate: photoGrid(context, small: small),
                  itemCount: assets.length,
                  itemBuilder: (context, index) => AssetTile(
                    asset: assets[index],
                    client: client,
                    source: AssetSource(name: 'search', assets: assets),
                  ),
                ),
      },
    );
  }
}
