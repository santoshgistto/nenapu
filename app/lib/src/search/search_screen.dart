import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../library/asset_tile.dart';
import 'search_controller.dart';

/// Find photos by describing what is in them.
class SearchScreen extends ConsumerWidget {
  const SearchScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(searchControllerProvider);
    final controller = ref.read(searchControllerProvider.notifier);
    final client = ref.watch(nenapuClientProvider);
    final columns = MediaQuery.orientationOf(context) == Orientation.landscape
        ? 5
        : 3;

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Describe a photo',
            border: InputBorder.none,
          ),
          onSubmitted: controller.submit,
        ),
      ),
      body: switch (state) {
        SearchIdle() => const _Note(
          icon: Icons.search,
          text: 'Try "beach sunset" or "birthday cake".',
        ),
        SearchNeedsModel(:final bytes, :final canDownload) => _Note(
          icon: Icons.download_outlined,
          text:
              'Search needs a one-time download of '
              '${searchMegabytes(bytes)} MB.',
          second: canDownload ? null : 'Connect to Wi-Fi to download it.',
          action: FilledButton(
            onPressed: canDownload ? controller.download : null,
            child: const Text('Download'),
          ),
        ),
        SearchDownloading(:final received, :final bytes) => _Note(
          icon: Icons.download_outlined,
          text:
              'Downloading: ${searchMegabytes(received)} of '
              '${searchMegabytes(bytes)} MB',
          action: LinearProgressIndicator(
            value: bytes == 0 ? null : received / bytes,
          ),
        ),
        SearchBusy() => const Center(child: CircularProgressIndicator()),
        SearchNothingIndexed() => const _Note(
          icon: Icons.manage_search,
          text: 'Nothing is indexed yet. Turn on the search index in Backup.',
        ),
        SearchNoMatches() => const _Note(
          icon: Icons.search_off,
          text: 'No matches.',
        ),
        SearchFailed(:final message) => _Note(
          icon: Icons.cloud_off_outlined,
          text: message,
          action: FilledButton(
            onPressed: controller.retry,
            child: const Text('Try again'),
          ),
        ),
        SearchResults(:final assets) =>
          client == null
              ? const SizedBox.shrink()
              : GridView.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 2,
                    crossAxisSpacing: 2,
                  ),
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

class _Note extends StatelessWidget {
  const _Note({
    required this.icon,
    required this.text,
    this.second,
    this.action,
  });

  final IconData icon;
  final String text;
  final String? second;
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
            Text(text, textAlign: TextAlign.center),
            if (second != null) ...[
              const SizedBox(height: 8),
              Text(
                second!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 24), action!],
          ],
        ),
      ),
    );
  }
}
