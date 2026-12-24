import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../albums/add_to_album.dart';
import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../favorites/favorite_button.dart';
import '../router.dart';
import '../tab_taps.dart';
import 'asset_tile.dart';
import 'selection.dart';
import 'tile_size.dart';
import 'timeline.dart';
import 'timeline_controller.dart';
import 'timeline_layout.dart';

const _headerHeight = 44.0;

/// The Photos tab: the whole library as a grid grouped by day.
class TimelineScreen extends ConsumerStatefulWidget {
  const TimelineScreen({super.key});

  @override
  ConsumerState<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends ConsumerState<TimelineScreen> {
  final _selection = Selection();

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _selection,
    builder: (context, _) =>
        SelectionScope(selection: _selection, child: _screen(context)),
  );

  Widget _screen(BuildContext context) {
    final timeline = ref.watch(timelineControllerProvider);
    final client = ref.watch(nenapuClientProvider);
    final assets = timeline.value?.assets ?? const [];
    _selection.keepOnly(assets);

    return Scaffold(
      appBar: _selection.isActive
          ? SelectionBar(
              selection: _selection,
              actions: [
                FavoriteButton(selection: _selection, assets: assets),
                AddToAlbumButton(selection: _selection, assets: assets),
              ],
            )
          : AppBar(
              title: const Text('Photos'),
              actions: const [TileSizeButton(), SizedBox(width: 4)],
            ),
      body: switch (timeline) {
        AsyncData(:final value) when client != null =>
          value.assets.isEmpty
              ? MessagePage(
                  message: Message(
                    art: const Prints(),
                    title: 'No photos yet',
                    body:
                        'Photos and videos you back up from this phone will '
                        'appear here.',
                    action: FilledButton(
                      onPressed: () => context.push(Routes.backup),
                      child: const Text('Set up backup'),
                    ),
                  ),
                )
              : _Grid(state: value, client: client, selection: _selection),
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
  const _Grid({
    required this.state,
    required this.client,
    required this.selection,
  });

  final TimelineState state;
  final NenapuClient client;
  final Selection selection;

  @override
  ConsumerState<_Grid> createState() => _GridState();
}

class _GridState extends ConsumerState<_Grid> {
  late var _sections = groupByDay(widget.state.assets);

  /// Where the photos were when last laid out.
  TimelineLayout? _layout;

  @override
  void didUpdateWidget(_Grid old) {
    super.didUpdateWidget(old);
    if (identical(old.state, widget.state)) return;
    _sections = groupByDay(widget.state.assets);
  }

  /// Moves the scroll position along with the photos on screen when any
  /// are added or removed, or the window or their size changes. Not at
  /// the top, where new photos should simply appear.
  ///
  /// Called just before the photos are laid out at [width].
  void _keepPlace(double width, int columns, double gap) {
    final last = _layout;
    if (last != null && last.isFor(_sections, width, columns)) return;
    final next = _layout = TimelineLayout(
      sections: _sections,
      width: width,
      columns: columns,
      gap: gap,
      headerHeight: _headerHeight,
    );
    final scroll = PrimaryScrollController.maybeOf(context);
    if (last == null || scroll == null || !scroll.hasClients) return;
    final position = scroll.position;
    if (position.pixels <= 0) return;
    position.correctPixels(last.samePlace(position.pixels, next));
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
    final small = ref.watch(smallTilesProvider).value ?? false;
    final grid = photoGrid(context, small: small);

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
        child: LayoutBuilder(
          builder: (context, constraints) {
            _keepPlace(
              constraints.maxWidth,
              grid.crossAxisCount,
              grid.mainAxisSpacing,
            );
            return CustomScrollView(
              primary: true,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                for (final section in _sections)
                  SliverMainAxisGroup(
                    slivers: [
                      SliverPersistentHeader(
                        pinned: true,
                        delegate: _DayHeader(
                          dayLabel(section.day),
                          dayDetail(section.day),
                        ),
                      ),
                      SliverGrid.builder(
                        gridDelegate: grid,
                        itemCount: section.assets.length,
                        itemBuilder: (context, index) => AssetTile(
                          asset: section.assets[index],
                          client: widget.client,
                          source: source,
                          selection: widget.selection,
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
            );
          },
        ),
      ),
    );
  }
}

class _DayHeader extends SliverPersistentHeaderDelegate {
  const _DayHeader(this.label, this.detail);

  final String label;
  final String? detail;

  @override
  double get minExtent => _headerHeight;

  @override
  double get maxExtent => _headerHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => SizedBox.expand(child: SectionHeading(label, detail: detail));

  @override
  bool shouldRebuild(_DayHeader oldDelegate) => oldDelegate.label != label;
}
