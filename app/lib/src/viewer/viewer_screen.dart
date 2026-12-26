import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_media/nenapu_media.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../backup/backup_controller.dart';
import '../backup/backup_store.dart';
import '../editing/edit_saver.dart';
import '../editing/edit_source.dart';
import '../favorites/favorite_button.dart' show favoriteFailed;
import '../favorites/favorite_marks.dart';
import '../library/asset.dart';
import '../library/asset_picture.dart';
import '../library/asset_repository.dart';
import '../library/asset_tile.dart';
import '../library/timeline.dart';
import '../library/timeline_controller.dart';
import '../people/photo_people.dart';
import '../router.dart';
import '../trash/delete_button.dart';
import '../trash/trash.dart';
import 'viewer_bars.dart';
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

  /// Whether the date and the actions are shown around the photo.
  bool _bars = true;

  /// Whether the details are beside the photo, in a wide window.
  bool _details = false;

  bool _deleting = false;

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

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.timeline);
    }
  }

  Future<void> _delete(Asset asset) async {
    if (_deleting) return;
    _deleting = true;
    try {
      final gone = ref.read(trashOfferedProvider)
          ? await moveToTrash(context, ref, [asset])
          : await _deleteForGood(asset);
      if (gone && mounted) _close();
    } finally {
      _deleting = false;
    }
  }

  /// On a server without a trash, or while that is not known.
  Future<bool> _deleteForGood(Asset asset) async {
    final trash = ref.read(trashProvider.notifier);
    final confirmed = await askToConfirm(
      context,
      message:
          'Delete from Nenapu? This cannot be undone. '
          '${ref.read(backupSupportedProvider) ? 'The copy on this phone is not affected.' : 'Copies on your phone are not affected.'}',
      confirm: 'Delete',
    );
    if (!confirmed || !mounted) return false;
    try {
      await ref.read(assetRepositoryProvider).delete(asset.id);
    } on Object {
      if (mounted) showNotice(context, deleteFailed);
      return false;
    }
    trash.removed({asset.id});
    return true;
  }

  Future<void> _mark(Asset asset, bool favorite) async {
    final done = await ref
        .read(favoriteMarksProvider.notifier)
        .mark(asset, favorite);
    if (!done && mounted) _say(favoriteFailed);
  }

  void _say(String message) => showNotice(context, message);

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

    final assets = ref.read(assetRepositoryProvider);
    final trash = ref.read(trashProvider.notifier);
    final saver = EditSaver(
      uploader: ref.read(editUploaderFactoryProvider)(client),
      ownerId: auth.userId,
      library: library,
      store: store,
      exists: client.exists,
      restore: (id) async {
        final photo = await assets.get(id);
        if (await trash.restore([photo]) == 0) {
          throw StateError('Not restored.');
        }
      },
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
    final timelines = ref.read(openTimelinesProvider)();
    final Asset edited;
    try {
      if (id == null) throw const FileUnavailable(404);
      edited = await ref.read(assetRepositoryProvider).get(id);
    } on Object {
      // It is saved; only showing it did not work.
      await Future.wait([for (final list in timelines) list.refresh()]);
      return;
    }
    if (!mounted) return;
    for (final list in timelines) {
      list.insert(edited);
    }
    final assets = [...?_assets];
    final at = assets.indexWhere((a) => a.id == original.id);
    if (at < 0) return;
    setState(() {
      _assets = assets..insert(at, edited);
      _zoomed = false;
    });
  }

  static bool _isWide(BuildContext context) =>
      FrameSize.of(context) != FrameSize.phone;

  void _escape() {
    if (_details && _isWide(context)) {
      setState(() => _details = false);
    } else {
      _close();
    }
  }

  void _showDetails(Asset asset) {
    if (_isWide(context)) {
      setState(() => _details = !_details);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => _Details(asset: asset),
    );
  }

  /// Goes one photo on or back. Does nothing past the ends.
  void _turn(int by) {
    final assets = _assets;
    final pages = _pages;
    final to = _index + by;
    if (assets == null || pages == null || !pages.hasClients) return;
    if (to < 0 || to >= assets.length) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      pages.jumpToPage(to);
    } else {
      pages.animateToPage(
        to,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Known by the time Delete is pressed.
    ref.watch(trashOfferedProvider);
    final assets = _assets;
    final client = ref.watch(nenapuClientProvider);
    final current = assets == null ? null : assets[_index];
    final favorite = current == null
        ? null
        : ref.watch(favoriteMarksProvider).of(current);
    final window = MediaQuery.sizeOf(context);
    // Two bars would leave little of the photo on a phone held sideways.
    final low = window.height < 500;
    final wide = _isWide(context);
    final actionsAtTop = low || wide;
    // A video is tapped to pause it, and somebody using a screen reader
    // could not find hidden buttons again.
    final bars =
        _bars ||
        current?.kind == AssetKind.video ||
        MediaQuery.accessibleNavigationOf(context);
    final actions = [
      if (current != null) ...[
        if (favorite != null)
          ViewerAction(
            label: 'Favorite',
            hint: favorite ? 'Remove from favorites' : 'Favorite',
            icon: favorite ? Icons.favorite : Icons.favorite_border,
            onPressed: () => _mark(current, !favorite),
          ),
        // Phones only, like backup: a browser has no way to upload yet.
        if (current.kind == AssetKind.photo &&
            ref.watch(backupSupportedProvider))
          ViewerAction(
            label: 'Edit',
            icon: Icons.edit_outlined,
            busy: _opening,
            onPressed: () => _edit(current),
          ),
        ViewerAction(
          label: 'Details',
          icon: Icons.info_outline,
          onPressed: () => _showDetails(current),
        ),
        ViewerAction(
          label: 'Delete',
          icon: Icons.delete_outline,
          onPressed: () => _delete(current),
        ),
      ],
    ];

    Widget surrounding(Widget child) => IgnorePointer(
      ignoring: !bars,
      child: ExcludeFocus(
        excluding: !bars,
        child: AnimatedOpacity(
          opacity: bars ? 1 : 0,
          duration: const Duration(milliseconds: 150),
          child: child,
        ),
      ),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _turn(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _turn(1),
        const SingleActivator(LogicalKeyboardKey.escape): _escape,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          // Over the photo, yet known to the screen, so that notices
          // appear above it instead of on the buttons.
          extendBody: true,
          bottomNavigationBar: actionsAtTop || actions.isEmpty
              ? null
              : surrounding(ViewerBottomBar(actions: actions)),
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_missing)
                      const Center(
                        child: Text(
                          "This photo isn't available any more.",
                          style: TextStyle(color: Colors.white),
                        ),
                      )
                    else if (assets == null || client == null)
                      const Center(child: CircularProgressIndicator())
                    else ...[
                      _photos(assets, client),
                      if (wide) ...[
                        if (_index > 0)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: surrounding(
                                ViewerTurnButton(
                                  label: 'Previous',
                                  icon: Icons.chevron_left,
                                  onPressed: () => _turn(-1),
                                ),
                              ),
                            ),
                          ),
                        if (_index < assets.length - 1)
                          Align(
                            alignment: Alignment.centerRight,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: surrounding(
                                ViewerTurnButton(
                                  label: 'Next',
                                  icon: Icons.chevron_right,
                                  onPressed: () => _turn(1),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ],
                    Align(
                      alignment: Alignment.topCenter,
                      child: surrounding(
                        ViewerTopBar(
                          onBack: _close,
                          asset: current,
                          actions: actionsAtTop ? actions : const [],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (wide && _details && current != null)
                _DetailsPanel(
                  asset: current,
                  onClose: () => setState(() => _details = false),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _photos(List<Asset> assets, NenapuClient client) => PageView.builder(
    controller: _pages,
    // A zoomed photo is panned with the same drag that would otherwise
    // turn the page.
    physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
    itemCount: assets.length,
    onPageChanged: (index) {
      setState(() {
        _index = index;
        _zoomed = false;
      });
      // In a browser, refreshing should bring this photo back, not the
      // first one. Phones ignore it.
      SystemNavigator.routeInformationUpdated(
        uri: Uri.parse(Routes.asset(assets[index].id)),
        replace: true,
      ).ignore();
      _fetchAhead().ignore();
    },
    itemBuilder: (context, index) {
      final asset = assets[index];
      final heroTag = index == _index ? widget.source?.heroTag(asset) : null;
      return KeyedSubtree(
        key: ValueKey('viewer-page-${asset.id}'),
        child: asset.kind == AssetKind.video
            ? _VideoPage(asset: asset, client: client, heroTag: heroTag)
            : _PhotoPage(
                asset: asset,
                client: client,
                heroTag: heroTag,
                onTap: () => setState(() => _bars = !_bars),
                onZoomChanged: (zoomed) {
                  if (index == _index && zoomed != _zoomed) {
                    setState(() => _zoomed = zoomed);
                  }
                },
              ),
      );
    },
  );
}

class _PhotoPage extends StatefulWidget {
  const _PhotoPage({
    required this.asset,
    required this.client,
    required this.onZoomChanged,
    required this.onTap,
    this.heroTag,
  });

  final Asset asset;
  final Object? heroTag;
  final NenapuClient client;
  final ValueChanged<bool> onZoomChanged;
  final VoidCallback onTap;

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
      onTap: widget.onTap,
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
      showNotice(context, "Couldn't play this video. Try again.");
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final playing = _playing;
    if (playing != null) {
      // Clear of the actions, because the player's own controls are at
      // its foot.
      return SafeArea(
        top: false,
        child: ref.watch(videoPlayerBuilderProvider)(context, playing),
      );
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

/// The details beside the photo.
class _DetailsPanel extends StatelessWidget {
  const _DetailsPanel({required this.asset, required this.onClose});

  final Asset asset;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Material(
    key: const ValueKey('details panel'),
    color: Theme.of(context).colorScheme.surface,
    child: SizedBox(
      width: 320,
      child: SafeArea(
        left: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Details',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close details',
                    icon: const Icon(Icons.close),
                    onPressed: onClose,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: _Details(asset: asset),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Details extends StatelessWidget {
  const _Details({required this.asset});

  final Asset asset;

  @override
  Widget build(BuildContext context) {
    // Scrollable, so every row stays reachable on a short screen.
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PhotoPeople(asset: asset),
            ListTile(
              leading: const Icon(Icons.calendar_today_outlined),
              title: const Text('Date'),
              subtitle: Text(switch (asset.takenFrom) {
                TakenFrom.name =>
                  '${assetDateTime(asset)}\nDate from the file name',
                TakenFrom.file ||
                TakenFrom.added => '${assetDateTime(asset)}\nDate not certain',
                _ => assetDateTime(asset),
              }),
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
