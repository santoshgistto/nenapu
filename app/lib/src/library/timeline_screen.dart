import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../albums/add_to_album.dart';
import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../backup/backup_controller.dart';
import '../favorites/favorite_button.dart';
import '../router.dart';
import '../tab_taps.dart';
import 'asset_tile.dart';
import 'selection.dart';
import 'tile_size.dart';
import 'timeline.dart';
import 'timeline_controller.dart';
import 'timeline_layout.dart';
import 'years.dart';

const _headerHeight = 44.0;

/// The Photos tab: the whole library as a grid grouped by day.
class TimelineScreen extends ConsumerStatefulWidget {
  const TimelineScreen({super.key});

  @override
  ConsumerState<TimelineScreen> createState() => _TimelineScreenState();
}

/// How the photos are grouped.
enum _View { days, months, years }

class _TimelineScreenState extends ConsumerState<TimelineScreen> {
  final _selection = Selection();
  var _view = _View.days;

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  void _show(_View view) {
    _selection.clear();
    setState(() => _view = view);
  }

  void _jump(DateTime? before) {
    _selection.clear();
    ref.read(timelineJumpProvider.notifier).to(before);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _selection,
    builder: (context, _) => _screen(context),
  );

  Widget _screen(BuildContext context) {
    // Kept while looking at old photos, for the way back.
    final newest = ref.watch(timelineControllerProvider);
    final before = ref.watch(timelineJumpProvider);
    final timeline = before == null
        ? newest
        : ref.watch(pastTimelineProvider(before));
    final client = ref.watch(nenapuClientProvider);
    final assets = timeline.value?.assets ?? const [];
    _selection.keepOnly(assets);

    final yearsOffered = ref.watch(yearsOfferedProvider);
    final view = _view == _View.years && !yearsOffered ? _View.days : _view;
    final viewSwitch = ViewSwitch(
      options: {
        _View.days: 'Days',
        _View.months: 'Months',
        if (yearsOffered) _View.years: 'Years',
      },
      selected: view,
      onSelected: _show,
    );
    final backsUp = ref.watch(backupSupportedProvider);
    final wide = FrameSize.of(context) != FrameSize.phone;

    // Back ends choosing, then returns to the newest photos.
    return PopScope(
      canPop: !_selection.isActive && before == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _selection.isActive ? _selection.clear() : _jump(null);
      },
      child: Scaffold(
        appBar: _selection.isActive
            ? SelectionBar(
                selection: _selection,
                actions: [
                  FavoriteButton(selection: _selection, assets: assets),
                  AddToAlbumButton(selection: _selection, assets: assets),
                ],
              )
            : AppBar(
                // A phone says "Photos" below, and has no room for both.
                title: wide
                    ? Row(
                        children: [
                          const Text('Photos'),
                          const SizedBox(width: 24),
                          Flexible(child: viewSwitch),
                        ],
                      )
                    : viewSwitch,
                actions: [
                  if (view != _View.years) const TileSizeButton(),
                  const SizedBox(width: 4),
                ],
              ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
        floatingActionButton:
            before == null || view == _View.years || _selection.isActive
            ? null
            : FloatingActionButton.extended(
                onPressed: () => _jump(null),
                icon: const Icon(Icons.arrow_upward),
                label: const Text('Back to newest'),
              ),
        body: switch (timeline) {
          _ when view == _View.years && client != null => YearsGrid(
            client: client,
            onOpen: (year, {required newest}) {
              _jump(newest ? null : DateTime(year + 1).toUtc());
              _show(_View.months);
            },
          ),
          AsyncData(:final value) when client != null =>
            value.assets.isEmpty
                ? MessagePage(
                    message: before != null
                        ? const Message(
                            icon: Icons.photo_library_outlined,
                            title: 'Nothing older than this',
                          )
                        : Message(
                            art: const Prints(),
                            title: 'No photos yet',
                            body: backsUp
                                ? 'Photos and videos you back up from this '
                                      'phone will appear here.'
                                : 'Turn on backup in the Nenapu app on your '
                                      'phone, and your photos appear here.',
                            action: backsUp
                                ? FilledButton(
                                    onPressed: () =>
                                        context.push(Routes.backup),
                                    child: const Text('Set up backup'),
                                  )
                                : null,
                          ),
                  )
                : _Grid(
                    // Old and new photos each start at the top.
                    key: ValueKey(before),
                    state: value,
                    before: before,
                    months: view == _View.months,
                    client: client,
                    selection: _selection,
                  ),
          AsyncError() => MessagePage(
            message: Message(
              icon: Icons.cloud_off_outlined,
              title: "Couldn't load your photos",
              body: 'Check your connection and that your server is on.',
              action: FilledButton(
                onPressed: () => ref.invalidate(
                  before == null
                      ? timelineControllerProvider
                      : pastTimelineProvider(before),
                ),
                child: const Text('Try again'),
              ),
            ),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

class _Grid extends ConsumerStatefulWidget {
  const _Grid({
    super.key,
    required this.state,
    required this.before,
    required this.months,
    required this.client,
    required this.selection,
  });

  final TimelineState state;

  /// Where these photos start; null for the newest.
  final DateTime? before;

  /// Grouped by month instead of by day.
  final bool months;
  final NenapuClient client;
  final Selection selection;

  @override
  ConsumerState<_Grid> createState() => _GridState();
}

class _GridState extends ConsumerState<_Grid> {
  late var _sections = _group();

  List<TimelineSection> _group() =>
      groupByDay(widget.state.assets, months: widget.months);

  TimelineController get _controller {
    final before = widget.before;
    return ref.read(
      before == null
          ? timelineControllerProvider.notifier
          : pastTimelineProvider(before).notifier,
    );
  }

  /// Where the photos were when last laid out.
  TimelineLayout? _layout;

  @override
  void didUpdateWidget(_Grid old) {
    super.didUpdateWidget(old);
    if (identical(old.state, widget.state) && old.months == widget.months) {
      return;
    }
    _sections = _group();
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
    final done = await _controller.refresh();
    if (done || !mounted) return;
    showNotice(context, "Couldn't refresh your photos.");
  }

  @override
  Widget build(BuildContext context) {
    scrollToTopOnTabTap(context, ref, 0);
    final controller = _controller;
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
                          widget.months
                              ? monthLabel(section.day)
                              : dayLabel(section.day),
                          widget.months ? null : dayDetail(section.day),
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
  bool shouldRebuild(_DayHeader oldDelegate) =>
      oldDelegate.label != label || oldDelegate.detail != detail;
}
