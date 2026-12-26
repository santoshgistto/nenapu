import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../albums/add_to_album.dart';
import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../backup/backup_controller.dart';
import '../favorites/favorite_button.dart';
import '../memories/memories.dart';
import '../memories/memory_row.dart';
import '../router.dart';
import '../tab_taps.dart';
import '../trash/delete_button.dart';
import 'asset.dart';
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
                  DeleteButton(selection: _selection, assets: assets),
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
            value.assets.isEmpty && !value.hasMore
                ? MessagePage(
                    message: before != null
                        ? const Message(
                            art: Napi(NapiPose.flashback),
                            title: 'Nothing older than this',
                          )
                        : Message(
                            art: const Napi(NapiPose.welcome),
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
          _ => const NapiLoading(),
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
  TimelineLayout _keepPlace(
    double width,
    int columns,
    double gap, {
    required double headingWidth,
    required double above,
  }) {
    // Each heading needs room above as little as one photo.
    final shared =
        FrameSize.of(context) != FrameSize.phone &&
        width / columns >= headingWidth;
    final last = _layout;
    if (last != null &&
        last.isFor(_sections, width, columns, shared: shared, above: above)) {
      return last;
    }
    final next = _layout = TimelineLayout(
      sections: _sections,
      width: width,
      columns: columns,
      gap: gap,
      headerHeight: _headerHeight,
      shared: shared,
      above: above,
    );
    final scroll = PrimaryScrollController.maybeOf(context);
    if (last == null || scroll == null || !scroll.hasClients) return next;
    final position = scroll.position;
    if (position.pixels > 0) {
      position.correctPixels(last.samePlace(position.pixels, next));
    }
    return next;
  }

  Future<void> _refresh() async {
    if (widget.before == null) {
      ref.read(memoriesProvider.notifier).refresh().ignore();
    }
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
    // Among the newest days only.
    final memories = widget.months || widget.before != null
        ? null
        : ref.watch(shownMemoriesProvider);
    final remembers = memories != null && memories.items.isNotEmpty;

    return RefreshIndicator(
      onRefresh: _refresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          // Not from the row of memories, which moves sideways.
          if (notification.depth > 0) return false;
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
            final margin = (photoPadding(context)?.horizontal ?? 0) / 2;
            final layout = _keepPlace(
              constraints.maxWidth - 2 * margin,
              grid.crossAxisCount,
              grid.mainAxisSpacing,
              headingWidth: MediaQuery.textScalerOf(context).scale(110),
              above: remembers ? MemoryRow.heightOf(context) : 0,
            );
            return CustomScrollView(
              primary: true,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (remembers)
                  SliverToBoxAdapter(
                    child: MemoryRow(client: widget.client, memories: memories),
                  ),
                for (final block in layout.blocks)
                  SliverMainAxisGroup(
                    slivers: [
                      SliverPersistentHeader(
                        pinned: true,
                        delegate: _DayHeader([
                          for (final section in block.sections)
                            _heading(section, block),
                        ]),
                      ),
                      SliverPadding(
                        padding: EdgeInsets.symmetric(horizontal: margin),
                        sliver: block.isShared
                            ? SliverToBoxAdapter(
                                child: _sharedRow(block, source),
                              )
                            : SliverGrid.builder(
                                gridDelegate: grid,
                                itemCount: block.assets.length,
                                itemBuilder: (context, index) =>
                                    _tile(block.assets[index], source),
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

  _Heading _heading(TimelineSection section, TimelineBlock block) {
    final photos = section.assets.length;
    // Beside others, no wider than its own photos.
    final narrow = block.isShared && photos == 1;
    return (
      label: widget.months
          ? monthLabel(section.day)
          : narrow
          ? shortDayLabel(section.day)
          : dayLabel(section.day),
      detail: widget.months || narrow ? null : dayDetail(section.day),
      width: block.widthOf(section),
    );
  }

  Widget _tile(Asset asset, AssetSource source) => AssetTile(
    asset: asset,
    client: widget.client,
    source: source,
    selection: widget.selection,
  );

  Widget _sharedRow(TimelineBlock block, AssetSource source) => Row(
    spacing: block.gap + TimelineBlock.daySpace,
    children: [
      for (final section in block.sections)
        Row(
          spacing: block.gap,
          children: [
            for (final asset in section.assets)
              SizedBox.square(
                dimension: block.tile,
                child: _tile(asset, source),
              ),
          ],
        ),
    ],
  );
}

/// What a heading says, and how far it is to the one beside it.
typedef _Heading = ({String label, String? detail, double width});

/// The headings of the days that share a row, or of one day.
class _DayHeader extends SliverPersistentHeaderDelegate {
  const _DayHeader(this.headings);

  final List<_Heading> headings;

  @override
  double get minExtent => _headerHeight;

  @override
  double get maxExtent => _headerHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, heading) in headings.indexed)
        if (index < headings.length - 1)
          SizedBox(
            width: heading.width,
            child: SectionHeading(
              heading.label,
              detail: heading.detail,
              tight: true,
            ),
          )
        else
          Expanded(
            child: SectionHeading(heading.label, detail: heading.detail),
          ),
    ],
  );

  @override
  bool shouldRebuild(_DayHeader old) => !listEquals(old.headings, headings);
}
