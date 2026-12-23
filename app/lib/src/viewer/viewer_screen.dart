import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_media/nenapu_media.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../library/asset.dart';
import '../library/asset_picture.dart';
import '../library/asset_repository.dart';
import '../library/timeline.dart';
import '../library/timeline_controller.dart';
import '../router.dart';

/// Builds the widget that plays the video at a URL. Swapped in tests,
/// where no real player exists.
typedef VideoPlayerBuilder = Widget Function(BuildContext context, Uri url);

final videoPlayerBuilderProvider = Provider<VideoPlayerBuilder>(
  (ref) =>
      (context, url) => NetworkVideo(url: url),
);

const _zoomedScale = 2.5;

/// One photo or video, full screen, with its neighbours a swipe away.
class ViewerScreen extends ConsumerStatefulWidget {
  const ViewerScreen({super.key, required this.assetId});

  final String assetId;

  @override
  ConsumerState<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends ConsumerState<ViewerScreen> {
  List<Asset>? _assets;
  bool _missing = false;
  PageController? _pages;
  int _index = 0;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  /// Uses the timeline's assets when the opened one is among them, so
  /// swiping follows the timeline. Otherwise fetches just that asset.
  Future<void> _resolve() async {
    final loaded = ref.read(timelineControllerProvider).value?.assets ?? [];
    final index = loaded.indexWhere((a) => a.id == widget.assetId);
    if (index >= 0) {
      _show(loaded, index);
      return;
    }
    try {
      final asset = await ref.read(assetRepositoryProvider).get(widget.assetId);
      if (mounted) setState(() => _show([asset], 0));
    } on Object {
      if (mounted) setState(() => _missing = true);
    }
  }

  void _show(List<Asset> assets, int index) {
    _assets = assets;
    _index = index;
    _pages = PageController(initialPage: index);
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.timeline);
    }
  }

  Future<void> _delete(Asset asset) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: const Text(
          'Delete from Nenapu? The copy on this phone is not affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(assetRepositoryProvider).delete(asset.id);
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't delete. Try again.")),
      );
      return;
    }
    ref.read(timelineControllerProvider.notifier).remove(asset.id);
    if (mounted) _close();
  }

  void _showDetails(Asset asset) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => _Details(asset: asset),
    );
  }

  @override
  Widget build(BuildContext context) {
    final assets = _assets;
    final client = ref.watch(nenapuClientProvider);
    final current = assets == null ? null : assets[_index];

    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.black45,
        foregroundColor: Colors.white,
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back),
          onPressed: _close,
        ),
        actions: [
          if (current != null) ...[
            IconButton(
              tooltip: 'Details',
              icon: const Icon(Icons.info_outline),
              onPressed: () => _showDetails(current),
            ),
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(current),
            ),
          ],
        ],
      ),
      body: _missing
          ? const Center(
              child: Text(
                "This photo isn't available any more.",
                style: TextStyle(color: Colors.white),
              ),
            )
          : assets == null || client == null
          ? const Center(child: CircularProgressIndicator())
          : PageView.builder(
              controller: _pages,
              // A zoomed photo is panned with the same drag that would
              // otherwise turn the page.
              physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
              itemCount: assets.length,
              onPageChanged: (index) => setState(() => _index = index),
              itemBuilder: (context, index) {
                final asset = assets[index];
                return KeyedSubtree(
                  key: ValueKey('viewer-page-${asset.id}'),
                  child: asset.kind == AssetKind.video
                      ? _VideoPage(asset: asset, client: client)
                      : _PhotoPage(
                          asset: asset,
                          client: client,
                          onZoomChanged: (zoomed) {
                            if (zoomed != _zoomed) {
                              setState(() => _zoomed = zoomed);
                            }
                          },
                        ),
                );
              },
            ),
    );
  }
}

class _PhotoPage extends StatefulWidget {
  const _PhotoPage({
    required this.asset,
    required this.client,
    required this.onZoomChanged,
  });

  final Asset asset;
  final NenapuClient client;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<_PhotoPage> {
  final _transform = TransformationController();
  Offset _tapPosition = Offset.zero;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_reportZoom);
  }

  @override
  void dispose() {
    _transform
      ..removeListener(_reportZoom)
      ..dispose();
    super.dispose();
  }

  void _reportZoom() =>
      widget.onZoomChanged(_transform.value.getMaxScaleOnAxis() > 1.01);

  void _toggleZoom() {
    if (_transform.value.getMaxScaleOnAxis() > 1.01) {
      _transform.value = Matrix4.identity();
      return;
    }
    // Zoom in around the point that was tapped.
    final p = _tapPosition;
    _transform.value = Matrix4.identity()
      ..translateByDouble(
        -p.dx * (_zoomedScale - 1),
        -p.dy * (_zoomedScale - 1),
        0,
        1,
      )
      ..scaleByDouble(_zoomedScale, _zoomedScale, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: (details) => _tapPosition = details.localPosition,
      onDoubleTap: _toggleZoom,
      child: InteractiveViewer(
        transformationController: _transform,
        minScale: 1,
        maxScale: 5,
        child: SizedBox.expand(
          child: AssetPicture(
            client: widget.client,
            asset: widget.asset,
            size: AssetImageSize.preview,
            fit: BoxFit.contain,
          ),
        ),
      ),
    );
  }
}

class _VideoPage extends ConsumerStatefulWidget {
  const _VideoPage({required this.asset, required this.client});

  final Asset asset;
  final NenapuClient client;

  @override
  ConsumerState<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends ConsumerState<_VideoPage> {
  Uri? _playing;
  bool _starting = false;

  Future<void> _play() async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      final token = await widget.client.fileTokens.token();
      if (!mounted) return;
      setState(() => _playing = widget.client.originalUrl(widget.asset, token));
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't play this video. Try again.")),
      );
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final playing = _playing;
    if (playing != null) {
      return ref.watch(videoPlayerBuilderProvider)(context, playing);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        AssetPicture(
          client: widget.client,
          asset: widget.asset,
          size: AssetImageSize.preview,
          fit: BoxFit.contain,
          // A video with no picture is a black page, like any player.
          fallback: const ColoredBox(color: Colors.black),
        ),
        Center(
          child: IconButton.filled(
            tooltip: 'Play',
            iconSize: 48,
            style: IconButton.styleFrom(
              backgroundColor: Colors.black54,
              foregroundColor: Colors.white,
            ),
            onPressed: _play,
            icon: const Icon(Icons.play_arrow),
          ),
        ),
      ],
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.asset});

  final Asset asset;

  @override
  Widget build(BuildContext context) {
    final when = asset.sortDate.toLocal();
    final time =
        '${when.hour.toString().padLeft(2, '0')}:'
        '${when.minute.toString().padLeft(2, '0')}';
    // A date far from today, so the label is always the written-out date.
    final date = dayLabel(when, today: DateTime(1900));

    // Scrollable, so every row stays reachable on a short screen.
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.calendar_today_outlined),
              title: const Text('Date'),
              subtitle: Text('$date, $time'),
            ),
            if (asset.width > 0 && asset.height > 0)
              ListTile(
                leading: const Icon(Icons.aspect_ratio),
                title: const Text('Size'),
                subtitle: Text('${asset.width} × ${asset.height}'),
              ),
            if (asset.kind == AssetKind.video)
              ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: const Text('Length'),
                subtitle: Text(formatDuration(asset.duration)),
              ),
            if (asset.hasLocation)
              ListTile(
                leading: const Icon(Icons.place_outlined),
                title: const Text('Location'),
                subtitle: Text(
                  '${asset.lat.toStringAsFixed(5)}, '
                  '${asset.lon.toStringAsFixed(5)}',
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
