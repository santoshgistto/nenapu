import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ai/nenapu_ai.dart' show Rect4;

import '../api/nenapu_client.dart';
import '../people/face_picture.dart' show faceSquare;
import 'asset.dart';

enum AssetImageSize {
  /// The 300x300 square used in grids.
  thumb,

  /// The whole picture, at most 448 on either side.
  whole,

  /// The screen-sized preview used in the viewer.
  preview,
}

/// Where an asset's image is cached. It names the asset, its preview
/// file and the size, and never the address, because addresses carry a
/// token that changes every few minutes.
String assetCacheKey(NenapuClient client, Asset asset, AssetImageSize size) =>
    '${client.baseUrl}|${asset.id}|${asset.previewFile}|${size.name}';

/// The address an asset's image is fetched from, with [token].
String assetImageUrl(
  NenapuClient client,
  Asset asset,
  AssetImageSize size,
  String token,
) => switch (size) {
  AssetImageSize.thumb => client.thumbUrl(asset, token),
  AssetImageSize.whole => client.indexUrl(asset, token),
  AssetImageSize.preview => client.previewUrl(asset, token),
}.toString();

/// Makes the image for an asset, given a current file token.
typedef AssetImageBuilder = ImageProvider Function(
  NenapuClient client,
  Asset asset,
  AssetImageSize size,
  String token,
);

/// Deletes the images kept on disk.
final forgetImagesProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    try {
      PaintingBinding.instance.imageCache.clear();
      await CachedNetworkImageProvider.defaultCacheManager.emptyCache();
    } on Object {
      // There may be none, as in a browser.
    }
  },
);

/// Images are kept on disk by cached_network_image, so they survive an
/// app restart. Swapped in tests, where there is no disk cache.
final assetImageBuilderProvider = Provider<AssetImageBuilder>(
  (ref) =>
      (client, asset, size, token) => CachedNetworkImageProvider(
        assetImageUrl(client, asset, size, token),
        cacheKey: assetCacheKey(client, asset, size),
      ),
);

/// Loads an asset's image directly, fetching its own token. It caches
/// in memory only; the app uses [assetImageBuilderProvider] instead.
class AssetImageProvider extends ImageProvider<AssetImageProvider> {
  const AssetImageProvider(this.client, this.asset, this.size);

  final NenapuClient client;
  final Asset asset;
  final AssetImageSize size;

  @override
  Future<AssetImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    AssetImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _load(decode),
      scale: 1,
      debugLabel: 'asset ${asset.id} ${size.name}',
    );
  }

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await client.download(
      (token) => Uri.parse(assetImageUrl(client, asset, size, token)),
    );
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is AssetImageProvider &&
      assetCacheKey(other.client, other.asset, other.size) ==
          assetCacheKey(client, asset, size);

  @override
  int get hashCode => assetCacheKey(client, asset, size).hashCode;
}

/// An asset's picture, or [fallback] (by default a quiet placeholder)
/// when there is none to show: no preview was uploaded, or it could not
/// be loaded.
class AssetPicture extends ConsumerStatefulWidget {
  const AssetPicture({
    super.key,
    required this.client,
    required this.asset,
    this.size = AssetImageSize.thumb,
    this.fit = BoxFit.cover,
    this.fallback,
    this.loading,
    this.crop,
  });

  final NenapuClient client;
  final Asset asset;
  final AssetImageSize size;
  final BoxFit fit;

  /// Shown when there is no picture. Defaults to a placeholder icon.
  final Widget? fallback;

  /// Shown until the picture arrives, which then fades in. Defaults to
  /// a plain tile, replaced at once.
  final Widget? loading;

  /// Shows only the square around this face, whatever [fit] says.
  final Rect4? crop;

  @override
  ConsumerState<AssetPicture> createState() => _AssetPictureState();
}

class _AssetPictureState extends ConsumerState<AssetPicture> {
  String? _token;
  bool _failed = false;
  bool _retried = false;

  @override
  void initState() {
    super.initState();
    _loadToken();
  }

  @override
  void didUpdateWidget(AssetPicture old) {
    super.didUpdateWidget(old);
    final same =
        assetCacheKey(old.client, old.asset, old.size) ==
        assetCacheKey(widget.client, widget.asset, widget.size);
    if (!same) {
      _token = null;
      _failed = false;
      _retried = false;
      _loadToken();
    }
  }

  Future<void> _loadToken() async {
    if (!widget.asset.hasPreview) return;
    _token = widget.client.fileTokens.current;
    if (_token != null) return;
    try {
      final token = await widget.client.fileTokens.token();
      if (mounted) setState(() => _token = token);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// The server refuses a token it no longer accepts, so one failure is
  /// retried with a fresh token before the placeholder is shown.
  void _onError() {
    if (!mounted || _failed) return;
    if (_retried) {
      setState(() => _failed = true);
      return;
    }
    _retried = true;
    widget.client.fileTokens.invalidate();
    setState(() => _token = null);
    _loadToken();
  }

  @override
  Widget build(BuildContext context) {
    final fallback = widget.fallback ?? const _Placeholder();
    if (!widget.asset.hasPreview || _failed) return fallback;

    final loading =
        widget.loading ??
        ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
        );
    final token = _token;
    if (token == null) return loading;

    final image = ref.watch(assetImageBuilderProvider)(
      widget.client,
      widget.asset,
      widget.size,
      token,
    );
    if (widget.crop case final crop?) {
      return _Cropped(
        // Another photo starts empty, rather than with the last one.
        key: ValueKey((
          token,
          assetCacheKey(widget.client, widget.asset, widget.size),
        )),
        image: image,
        face: crop,
        loading: loading,
        onError: _onError,
      );
    }
    return Image(
      // A new token means a new attempt, so the old error is dropped.
      key: ValueKey(token),
      image: image,
      fit: widget.fit,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _onError());
        return loading;
      },
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded) return child;
        if (widget.loading == null) return frame != null ? child : loading;
        return Stack(
          fit: StackFit.passthrough,
          children: [
            loading,
            AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 150),
              child: child,
            ),
          ],
        );
      },
    );
  }
}

/// The square around a face. It is worked out from the picture itself, so
/// it holds however the photo was stored.
class _Cropped extends StatefulWidget {
  const _Cropped({
    super.key,
    required this.image,
    required this.face,
    required this.loading,
    required this.onError,
  });

  final ImageProvider image;
  final Rect4 face;
  final Widget loading;
  final VoidCallback onError;

  @override
  State<_Cropped> createState() => _CroppedState();
}

class _CroppedState extends State<_Cropped> {
  ImageStream? _stream;
  ImageInfo? _info;
  late final _listener = ImageStreamListener(
    (info, _) {
      if (!mounted) return info.dispose();
      setState(() {
        _info?.dispose();
        _info = info;
      });
    },
    // Later, because it can fail while this is being built.
    onError: (_, _) => scheduleMicrotask(() {
      if (mounted) widget.onError();
    }),
  );

  void _resolve() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(_Cropped old) {
    super.didUpdateWidget(old);
    if (old.image != widget.image) _resolve();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _info?.image;
    if (image == null) return widget.loading;
    return CustomPaint(
      painter: _FacePainter(image, widget.face),
      size: Size.infinite,
    );
  }
}

class _FacePainter extends CustomPainter {
  const _FacePainter(this.image, this.face);

  final ui.Image image;
  final Rect4 face;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(
    image,
    faceSquare(face, image.width.toDouble(), image.height.toDouble()),
    Offset.zero & size,
    Paint()..filterQuality = FilterQuality.medium,
  );

  @override
  bool shouldRepaint(_FacePainter old) =>
      old.image != image || old.face != face;
}

class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: Icon(Icons.image_outlined, color: colors.onSurfaceVariant),
      ),
    );
  }
}
