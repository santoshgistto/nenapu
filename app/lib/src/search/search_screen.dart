import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../api/nenapu_client.dart';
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
        SearchResults() when client == null => const SizedBox.shrink(),
        SearchResults(:final assets, :final weaker) => _Results(
          // Closed again for another search.
          key: ObjectKey(state),
          assets: assets,
          weaker: weaker,
          client: client!,
          small: small,
        ),
      },
    );
  }
}

class _Results extends StatefulWidget {
  const _Results({
    super.key,
    required this.assets,
    required this.weaker,
    required this.client,
    required this.small,
  });

  final List<Found> assets;
  final List<Found> weaker;
  final NenapuClient client;
  final bool small;

  @override
  State<_Results> createState() => _ResultsState();
}

class _ResultsState extends State<_Results> {
  /// Shows the weaker ones too, and how well each photo matches.
  bool _all = false;

  Widget _grid(List<Found> found, String name) {
    final source = AssetSource(
      name: name,
      assets: [for (final f in found) f.asset],
    );
    return SliverPadding(
      padding: photoPadding(context) ?? EdgeInsets.zero,
      sliver: SliverGrid.builder(
        gridDelegate: photoGrid(context, small: widget.small),
        itemCount: found.length,
        itemBuilder: (context, index) {
          final tile = AssetTile(
            asset: found[index].asset,
            client: widget.client,
            source: source,
          );
          if (!_all) return tile;
          return Stack(
            fit: StackFit.expand,
            children: [
              tile,
              Positioned(
                left: 6,
                bottom: 4,
                child: IgnorePointer(
                  child: Text(
                    '${(found[index].score * 100).round()}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      shadows: [Shadow(blurRadius: 4)],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CustomScrollView(
    slivers: [
      if (widget.assets.isEmpty)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 32, 24, 8),
            child: Message(
              art: Napi(NapiPose.search),
              title: 'No good matches.',
            ),
          ),
        )
      else
        _grid(widget.assets, 'search'),
      if (widget.weaker.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: _all
                  ? const Text('Weaker matches')
                  : TextButton(
                      onPressed: () => setState(() => _all = true),
                      child: Text(
                        'Show ${widget.weaker.length} weaker '
                        '${widget.weaker.length == 1 ? 'match' : 'matches'}',
                      ),
                    ),
            ),
          ),
        ),
      if (_all) _grid(widget.weaker, 'search-weaker'),
    ],
  );
}
