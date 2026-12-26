import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../accounts/server_account.dart' show formatBytes;
import '../auth/auth_controller.dart';
import '../library/asset.dart';
import '../library/asset_picture.dart';
import '../library/selection.dart';
import '../library/timeline.dart' show formatDuration;
import '../settings/settings_frame.dart';
import 'trash.dart';
import 'trash_repository.dart';

/// The time used to count the days that are left. Swapped in tests.
final trashClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// How many days [asset] has left of [days]. The clocks of this device
/// and of the server may differ.
@visibleForTesting
int daysLeft(Asset asset, int days, DateTime now) {
  final since = asset.trashedAt;
  if (since == null) return days;
  final left = since.add(Duration(days: days)).difference(now);
  return (left.inMinutes / Duration.minutesPerDay).ceil().clamp(0, days);
}

({String text, String spoken}) _badge(int left) => switch (left) {
  0 => (text: 'Today', spoken: 'deleted for good today'),
  1 => (text: '1 day', spoken: 'deleted for good in 1 day'),
  _ => (text: '$left days', spoken: 'deleted for good in $left days'),
};

/// What was deleted lately, to bring back or to delete for good.
class TrashScreen extends ConsumerStatefulWidget {
  const TrashScreen({super.key});

  @override
  ConsumerState<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends ConsumerState<TrashScreen> {
  static const _perPage = 200;

  final _selection = Selection();
  List<Asset>? _items;
  bool _more = false;
  bool _failed = false;
  bool _loadingMore = false;

  /// Something is being restored or deleted.
  bool _busy = false;

  /// Counts readings, so that the answer to an old one is dropped.
  int _latest = 0;

  TrashRepository get _repo => ref.read(trashRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  /// Reads everything shown so far again.
  Future<void> _load() async {
    final run = ++_latest;
    try {
      final wanted = _items?.length ?? 0;
      final items = <String, Asset>{};
      var more = true;
      for (var page = 1; more && (page == 1 || items.length < wanted); page++) {
        final answer = await _repo.list(page: page);
        if (!mounted || run != _latest) return;
        for (final asset in answer.items) {
          items[asset.id] = asset;
        }
        more = answer.more;
      }
      setState(() {
        _items = items.values.toList();
        _more = more;
        _failed = false;
      });
    } on Object {
      if (!mounted || run != _latest) return;
      if (_items == null) {
        setState(() => _failed = true);
      } else {
        showNotice(context, "Couldn't refresh the trash.");
      }
    }
  }

  Future<void> _refresh() async {
    await Future.wait([_load(), ref.read(trashProvider.notifier).refresh()]);
  }

  Future<void> _loadMore() async {
    final items = _items;
    if (items == null || !_more || _loadingMore || _busy) return;
    _loadingMore = true;
    final run = _latest;
    try {
      // Some may have left since the last page, so it can start among
      // those already here.
      var page = items.length ~/ _perPage + 1;
      final known = {for (final asset in items) asset.id};
      TrashPage answer;
      List<Asset> added;
      do {
        answer = await _repo.list(page: page++);
        if (!mounted || run != _latest) return;
        added = [
          for (final asset in answer.items)
            if (!known.contains(asset.id)) asset,
        ];
      } while (added.isEmpty && answer.more);
      setState(() {
        _items = [...items, ...added];
        _more = answer.more;
      });
    } on Object {
      // Tried again when scrolling on.
    } finally {
      _loadingMore = false;
    }
  }

  List<Asset> get _chosen => [
    for (final asset in _items ?? const <Asset>[])
      if (_selection.contains(asset.id)) asset,
  ];

  /// Runs [change], which returns how many of [assets] it did, and takes
  /// those off the page.
  Future<int> _change(
    List<Asset> assets,
    Future<int> Function(List<Asset> assets) change,
  ) async {
    setState(() => _busy = true);
    final done = await change(assets);
    if (!mounted) return done;
    final gone = {for (final asset in assets.take(done)) asset.id};
    // A reading under way may still have them.
    _latest++;
    setState(() {
      _busy = false;
      _items = [
        for (final asset in _items!)
          if (!gone.contains(asset.id)) asset,
      ];
    });
    _load().ignore();
    return done;
  }

  Future<void> _restore() async {
    final chosen = _chosen;
    final done = await _change(
      chosen,
      ref.read(trashProvider.notifier).restore,
    );
    if (!mounted) return;
    showNotice(
      context,
      done < chosen.length
          ? "Couldn't restore everything. Try again."
          : done == 1
          ? 'Restored'
          : '$done restored',
    );
  }

  Future<void> _deleteForever() async {
    final chosen = _chosen;
    if (!await _sure(chosen.length)) return;
    final done = await _change(
      chosen,
      ref.read(trashProvider.notifier).deleteForGood,
    );
    if (!mounted || done == chosen.length) return;
    showNotice(context, "Couldn't delete everything. Try again.");
  }

  Future<void> _empty() async {
    final trash = ref.read(trashProvider.notifier);
    // How many there are now, not when the app was opened.
    await trash.refresh();
    if (!mounted) return;
    final counted = ref.read(trashProvider).value;
    if (counted == null || counted.total == 0) return _load();
    if (!await _sure(counted.total)) return;
    setState(() => _busy = true);
    final done = await trash.empty(counted);
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
    if (!mounted || done) return;
    showNotice(context, "Couldn't delete everything. Try again.");
  }

  Future<bool> _sure(int count) async {
    final sure = await askToConfirm(
      context,
      message:
          'Delete ${photoCount(count)} forever? This cannot be undone. '
          'Copies on your phone stay there.',
      confirm: 'Delete forever',
    );
    return sure && mounted;
  }

  @override
  Widget build(BuildContext context) {
    // Undo works from here too.
    ref.listen(deletedPhotosProvider, (_, _) {
      if (!_busy) _load();
    });
    return ListenableBuilder(
      listenable: _selection,
      builder: (context, _) =>
          SelectionScope(selection: _selection, child: _screen(context)),
    );
  }

  Widget _screen(BuildContext context) {
    final items = _items;
    _selection.keepOnly(items ?? const []);
    final summary = ref.watch(trashProvider);
    final tooOld = summary.hasValue && summary.value == null;
    return SettingsFrame(
      section: SettingsSection.trash,
      actions: [
        if (items != null && items.isNotEmpty)
          PopupMenuButton<void>(
            tooltip: 'Trash options',
            enabled: !_busy,
            itemBuilder: (context) => [
              PopupMenuItem(onTap: _empty, child: const Text('Empty trash')),
            ],
          ),
      ],
      selectionBar: _selection.isActive
          ? SelectionBar(
              selection: _selection,
              actions: [
                // In words: two bins side by side are easy to mix up.
                TextButton(
                  onPressed: _busy ? null : _restore,
                  child: const Text('Restore'),
                ),
                IconButton(
                  tooltip: 'Delete forever',
                  icon: const Icon(Icons.delete_forever_outlined),
                  onPressed: _busy ? null : _deleteForever,
                ),
              ],
            )
          : null,
      body: tooOld
          ? const MessagePage(
              message: Message(
                icon: Icons.delete_outline,
                title: 'Your server has no trash yet',
                body: 'Update the server to get one.',
              ),
            )
          : _failed
          ? MessagePage(
              message: Message(
                icon: Icons.cloud_off_outlined,
                title: "Couldn't load the trash",
                body: 'Check your connection and that your server is on.',
                action: FilledButton(
                  onPressed: () {
                    setState(() => _failed = false);
                    _refresh();
                  },
                  child: const Text('Try again'),
                ),
              ),
            )
          : items == null
          ? const NapiLoading()
          : items.isEmpty
          ? MessagePage(
              message: Message(
                icon: Icons.delete_outline,
                title: 'Trash is empty',
                body:
                    'Photos you delete stay here for '
                    '${summary.value?.days ?? 30} days.',
              ),
            )
          : _grid(context, items, summary.value),
    );
  }

  Widget _grid(BuildContext context, List<Asset> items, TrashSummary? summary) {
    final client = ref.watch(nenapuClientProvider);
    final theme = Theme.of(context);
    final days = summary?.days ?? 30;
    final now = ref.watch(trashClockProvider)();
    if (client == null) return const SizedBox.shrink();
    return RefreshIndicator(
      onRefresh: _refresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          final metrics = notification.metrics;
          if (metrics.extentAfter < metrics.viewportDimension * 2) _loadMore();
          return false;
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Text(
                  'Photos are deleted for good after $days days. '
                  '${summary == null ? '' : 'They still use ${formatBytes(summary.bytes)} on your server.'}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            if (_busy)
              const SliverToBoxAdapter(
                child: LinearProgressIndicator(
                  semanticsLabel: 'Working on your photos',
                ),
              ),
            SliverPadding(
              padding: photoPadding(context) ?? EdgeInsets.zero,
              sliver: SliverGrid.builder(
                // In a wide window this page is narrower than most grids.
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 144,
                  mainAxisSpacing: photoGap(context),
                  crossAxisSpacing: photoGap(context),
                ),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final asset = items[index];
                  void choose() => _selection.toggle(asset.id);
                  return PhotoTile(
                    key: ValueKey('trash-${asset.id}'),
                    picture: AssetPicture(client: client, asset: asset),
                    videoLength: asset.kind == AssetKind.video
                        ? formatDuration(asset.duration)
                        : null,
                    badge: _badge(daysLeft(asset, days, now)),
                    chosen: _selection.isActive
                        ? _selection.contains(asset.id)
                        : null,
                    onTap: _busy ? null : choose,
                    onLongPress: _busy ? null : choose,
                    onChoose: _busy ? null : choose,
                  );
                },
              ),
            ),
            if (_more)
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
