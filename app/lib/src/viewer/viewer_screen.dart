import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_media/nenapu_media.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../backup/backup_controller.dart';
import '../backup/backup_store.dart';
import '../editing/edit_saver.dart';
import '../editing/edit_source.dart';
import '../library/asset.dart';
import '../library/asset_picture.dart';
import '../library/asset_repository.dart';
import '../library/asset_tile.dart';
import '../library/timeline.dart';
import '../library/timeline_controller.dart';
import '../router.dart';
import 'viewer_picture.dart';

/// Builds the widget that plays the video at a URL. Swapped in tests,
/// where no real player exists.
typedef VideoPlayerBuilder = Widget Function(BuildContext context, Uri url);

final videoPlayerBuilderProvider = Provider<VideoPlayerBuilder>(
  (ref) =>
      (context, url) => NetworkVideo(url: url),
);

/// Builds the screen that edits a photo. Swapped in tests, where drawing
/// a real edit takes too long.
typedef PhotoEditorBuilder = Widget Function(
  BuildContext context,
  Uint8List photo,
  SaveEditedPhoto onSave,
);

final photoEditorBuilderProvider = Provider<PhotoEditorBuilder>(
  (ref) =>
      (context, photo, onSave) =>
          PhotoEditorScreen(photo: photo, onSave: onSave),
);

/// Tells the user where an edit went.
@visibleForTesting
String savedMessage({required bool toPhone, required bool phoneCopyFailed}) {
  if (phoneCopyFailed) {
    return "Saved to Nenapu. Couldn't save a copy to this phone.";
  }
  return toPhone ? 'Saved to Nenapu and this phone.' : 'Saved to Nenapu.';
}

const _zoomedScale = 2.5;

/// One photo or video, full screen, with its neighbours a swipe away.
class ViewerScreen extends ConsumerStatefulWidget {
  const ViewerScreen({super.key, required this.assetId, this.source});

  final String assetId;

  /// The photos it was opened from, when it was opened from a grid.
  final AssetSource? source;

  @override
  ConsumerState<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends ConsumerState<ViewerScreen> {
  List<Asset>? _assets;
  bool _missing = false;
  PageController? _pages;
  int _index = 0;
  bool _zoomed = false;

  /// Whether a photo is being fetched for the editor.
  bool _opening = false;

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

  /// Swiping follows the grid the photo was opened from, or else the
  /// timeline when the photo is in it. Otherwise fetches just that asset.
  Future<void> _resolve() async {
    final loaded =
        widget.source?.assets ??
        ref.read(timelineControllerProvider).value?.assets ??
        [];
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
    _fetchAhead().ignore();
  }

  /// Loads the photos on either side once the current one is here, so
  /// that they are ready to be swiped to.
  Future<void> _fetchAhead() async {
    final assets = _assets;
    final client = ref.read(nenapuClientProvider);
    if (assets == null || client == null) return;
    final index = _index;
    Future<void> fetch(int at) async {
      if (at < 0 || at >= assets.length || !assets[at].hasPreview) return;
      final token = await client.fileTokens.token();
      if (!mounted || _index != index) return;
      final image = ref.read(assetImageBuilderProvider)(
        client,
        assets[at],
        AssetImageSize.preview,
        token,
      );
      // A picture that fails is tried again when it is shown.
      await precacheImage(image, context, onError: (_, _) {});
    }

    await fetch(index);
    await Future.wait([fetch(index + 1), fetch(index - 1)]);
  }

  void _close({bool deleted = false}) {
    if (context.canPop()) {
      context.pop(deleted);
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
    if (mounted) _close(deleted: true);
  }

  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _edit(Asset asset) async {
    final client = ref.read(nenapuClientProvider);
    final auth = ref.read(authControllerProvider);
    if (_opening || client == null || auth is! SignedIn) return;

    final library = ref.read(localLibraryProvider);
    final EditSource source;
    final Uint8List? photo;
    final BackupStore store;
    setState(() => _opening = true);
    try {
      store = await ref.read(backupStoreProvider.future);
      source = await loadEditSource(
        asset: asset,
        client: client,
        store: store,
        library: library,
      );
      photo = await photoForEditing(source.bytes);
    } on Object {
      if (mounted) _say("Couldn't open this photo. Try again.");
      return;
    } finally {
      if (mounted) setState(() => _opening = false);
    }
    // The user may have gone back or swiped on in the meantime.
    if (!mounted ||
        ModalRoute.of(context)?.isCurrent == false ||
        _assets?[_index].id != asset.id) {
      return;
    }
    if (photo == null) {
      _say("This photo can't be edited here.");
      return;
    }
    final Uint8List ready = photo;

    final saver = EditSaver(
      uploader: ref.read(editUploaderFactoryProvider)(client),
      ownerId: auth.userId,
      library: library,
      store: store,
      exists: client.exists,
      workDir: Directory.systemTemp,
    );
    EditSaved? saved;
    Future<String?> save(Uint8List jpeg) async {
      final outcome = await saver.save(
        asset: asset,
        jpeg: jpeg,
        toPhone: source.onThisPhone,
      );
      switch (outcome) {
        case EditSaved():
          saved = outcome;
          return null;
        case EditNotSaved(:final message):
          return message;
      }
    }

    final editor = ref.read(photoEditorBuilderProvider);
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => editor(context, ready, save),
      ),
    );
    final result = saved;
    if (result == null || !mounted) return;
    _say(
      savedMessage(
        toPhone: source.onThisPhone,
        phoneCopyFailed: result.phoneCopyFailed,
      ),
    );
    await _showEdited(result.remoteId, original: asset);
  }

  /// Puts the new photo in the timeline and in front of the user, just
  /// before its original.
  Future<void> _showEdited(String? id, {required Asset original}) async {
    final timeline = ref.read(timelineControllerProvider.notifier);
    final Asset edited;
    try {
      if (id == null) throw const FileUnavailable(404);
      edited = await ref.read(assetRepositoryProvider).get(id);
    } on Object {
      // It is saved; only showing it did not work.
      await timeline.refresh();
      return;
    }
    if (!mounted) return;
    timeline.insert(edited);
    final assets = [...?_assets];
    final at = assets.indexWhere((a) => a.id == original.id);
    if (at < 0) return;
    setState(() {
      _assets = assets..insert(at, edited);
      _zoomed = false;
    });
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
    // Phones only, like backup: a browser has no way to upload yet.
    final canEdit = ref.watch(backupSupportedProvider);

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
            if (current.kind == AssetKind.photo && canEdit)
              _opening
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      tooltip: 'Edit',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _edit(current),
                    ),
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
              onPageChanged: (index) {
                setState(() => _index = index);
                _fetchAhead().ignore();
              },
              itemBuilder: (context, index) {
                final asset = assets[index];
                final heroTag = index == _index
                    ? widget.source?.heroTag(asset)
                    : null;
                return KeyedSubtree(
                  key: ValueKey('viewer-page-${asset.id}'),
                  child: asset.kind == AssetKind.video
                      ? _VideoPage(
                          asset: asset,
                          client: client,
                          heroTag: heroTag,
                        )
                      : _PhotoPage(
                          asset: asset,
                          client: client,
                          heroTag: heroTag,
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
    this.heroTag,
  });

  final Asset asset;
  final Object? heroTag;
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
          child: ViewerPicture(
            client: widget.client,
            asset: widget.asset,
            heroTag: widget.heroTag,
          ),
        ),
      ),
    );
  }
}

class _VideoPage extends ConsumerStatefulWidget {
  const _VideoPage({required this.asset, required this.client, this.heroTag});

  final Asset asset;
  final Object? heroTag;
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
        ViewerPicture(
          client: widget.client,
          asset: widget.asset,
          heroTag: widget.heroTag,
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
