import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../indexing/index_controller.dart';
import '../router.dart';
import '../tab_taps.dart';
import 'asset_tile.dart';
import 'timeline.dart';
import 'timeline_controller.dart';
import 'timeline_layout.dart';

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
              ? MessagePage(
                  message: Message(
                    icon: Icons.photo_library_outlined,
                    title: 'No photos yet',
                    body:
                        'Photos and videos you back up from this phone will '
                        'appear here.',
                    action: FilledButton(
                      onPressed: () => context.go(Routes.backup),
                      child: const Text('Set up backup'),
                    ),
                  ),
                )
              : _Grid(state: value, client: client),
        AsyncError() => MessagePage(
          message: Message(
            icon: Icons.cloud_off_outlined,
            title: "Couldn't load your photos",
            body: 'Check your connection and that your server is on.',
            action: FilledButton(
              onPressed: () => ref.invalidate(timelineControllerProvider),
              child: const Text('Try again'),
            ),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _Grid extends ConsumerStatefulWidget {
  const _Grid({required this.state, required this.client});

  final TimelineState state;
  final NenapuClient client;

  @override
  ConsumerState<_Grid> createState() => _GridState();
}

class _GridState extends ConsumerState<_Grid> {
  late var _sections = groupByDay(widget.state.assets);
  int _columns = 3;

  @override
  void didUpdateWidget(_Grid old) {
    super.didUpdateWidget(old);
    if (identical(old.state, widget.state)) return;
    final before = _sections;
    _sections = groupByDay(widget.state.assets);
    _keepPlace(before);
  }

  /// Moves the scroll position along with the photos on screen, unless
  /// the user is at the top, where new photos should simply appear.
  void _keepPlace(List<TimelineSection> before) {
    final scroll = PrimaryScrollController.maybeOf(context);
    if (scroll == null || !scroll.hasClients) return;
    final position = scroll.position;
    final box = position.context.storageContext.findRenderObject();
    if (position.pixels <= 0 || box is! RenderBox || !box.hasSize) return;
    TimelineLayout layout(List<TimelineSection> sections) => TimelineLayout(
      sections: sections,
      width: box.size.width,
      columns: _columns,
      gap: _gap,
      headerHeight: _headerHeight,
    );
    position.correctPixels(
      layout(before).samePlace(position.pixels, layout(_sections)),
    );
  }

  Future<void> _refresh() async {
    final done = await ref.read(timelineControllerProvider.notifier).refresh();
    if (done || !mounted) return;
    showNotice(context, "Couldn't refresh your photos.");
  }

  @override
  Widget build(BuildContext context) {
    scrollToTopOnTabTap(context, ref, 0);
    final controller = ref.read(timelineControllerProvider.notifier);
    final state = widget.state;
    final source = AssetSource(name: 'timeline', assets: state.assets);
    final columns = _columns =
        MediaQuery.orientationOf(context) == Orientation.landscape ? 5 : 3;

    return RefreshIndicator(
      onRefresh: _refresh,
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
          primary: true,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            for (final section in _sections)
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
                    itemBuilder: (context, index) => AssetTile(
                      asset: section.assets[index],
                      client: widget.client,
                      source: source,
                    ),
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
  ) => SizedBox.expand(child: SectionHeading(label));

  @override
  bool shouldRebuild(_DayHeader oldDelegate) => oldDelegate.label != label;
}
