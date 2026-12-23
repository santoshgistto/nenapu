import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../indexing/index_controller.dart';
import '../router.dart';
import 'asset.dart';
import 'asset_picture.dart';
import 'timeline.dart';
import 'timeline_controller.dart';

const _gap = 2.0;
const _headerHeight = 44.0;

/// The Photos tab: the whole library as a grid grouped by day.
class TimelineScreen extends ConsumerWidget {
  const TimelineScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timeline = ref.watch(timelineControllerProvider);
    final client = ref.watch(nenapuClientProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Photos'),
        actions: [
          // Search runs a model on the device, so it is offered only
          // where indexing is.
          if (ref.watch(indexSupportedProvider))
            IconButton(
              tooltip: 'Search',
              icon: const Icon(Icons.search),
              onPressed: () => context.push(Routes.search),
            ),
        ],
      ),
      body: switch (timeline) {
        AsyncData(:final value) when client != null =>
          value.assets.isEmpty
              ? _Empty(onSetUp: () => context.go(Routes.backup))
              : _Grid(state: value, client: client),
        AsyncError() => _LoadError(
          onRetry: () => ref.invalidate(timelineControllerProvider),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _Grid extends ConsumerWidget {
  const _Grid({required this.state, required this.client});

  final TimelineState state;
  final NenapuClient client;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(timelineControllerProvider.notifier);
    final sections = groupByDay(state.assets);
    final columns = MediaQuery.orientationOf(context) == Orientation.landscape
        ? 5
        : 3;

    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          // Fetch the next page while there are still two screens of
          // photos left to scroll through.
          final metrics = notification.metrics;
          if (metrics.extentAfter < metrics.viewportDimension * 2) {
            controller.loadMore();
          }
          return false;
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            for (final section in sections)
              SliverMainAxisGroup(
                slivers: [
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: _DayHeader(dayLabel(section.day)),
                  ),
                  SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: _gap,
                      crossAxisSpacing: _gap,
                    ),
                    itemCount: section.assets.length,
                    itemBuilder: (context, index) =>
                        AssetTile(asset: section.assets[index], client: client),
                  ),
                ],
              ),
            if (state.hasMore)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DayHeader extends SliverPersistentHeaderDelegate {
  const _DayHeader(this.label);

  final String label;

  @override
  double get minExtent => _headerHeight;

  @override
  double get maxExtent => _headerHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(label, style: theme.textTheme.titleSmall),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_DayHeader oldDelegate) => oldDelegate.label != label;
}

/// One photo or video in a grid. Tapping opens it in the viewer.
class AssetTile extends StatelessWidget {
  const AssetTile({super.key, required this.asset, required this.client});

  final Asset asset;
  final NenapuClient client;

  @override
  Widget build(BuildContext context) {
    final isVideo = asset.kind == AssetKind.video;
    return Semantics(
      button: true,
      label: isVideo ? 'Video' : 'Photo',
      child: GestureDetector(
        key: ValueKey('tile-${asset.id}'),
        onTap: () => context.push(Routes.asset(asset.id)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AssetPicture(client: client, asset: asset),
            if (isVideo)
              Positioned(
                right: 4,
                bottom: 4,
                child: _DurationBadge(asset.duration),
              ),
          ],
        ),
      ),
    );
  }
}

class _DurationBadge extends StatelessWidget {
  const _DurationBadge(this.duration);

  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.play_arrow, size: 14, color: Colors.white),
            Text(
              formatDuration(duration),
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onSetUp});

  final VoidCallback onSetUp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Message(
      icon: Icons.photo_library_outlined,
      title: 'No photos yet',
      body: "Photos and videos you back up from this phone will appear here.",
      action: FilledButton(
        onPressed: onSetUp,
        child: const Text('Set up backup'),
      ),
      theme: theme,
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return _Message(
      icon: Icons.cloud_off_outlined,
      title: "Couldn't load your photos",
      body: 'Check your connection and that your server is on.',
      action: FilledButton(onPressed: onRetry, child: const Text('Try again')),
      theme: Theme.of(context),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
    required this.theme,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget action;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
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
            const SizedBox(height: 24),
            action,
          ],
        ),
      ),
    );
  }
}
