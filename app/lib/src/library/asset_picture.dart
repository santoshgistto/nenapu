import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/nenapu_client.dart';
import 'asset.dart';

enum AssetImageSize {
  /// The 300x300 square used in grids.
  thumb,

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
  AssetImageSize.preview => client.previewUrl(asset, token),
}.toString();

/// Makes the image for an asset, given a current file token.
typedef AssetImageBuilder = ImageProvider Function(
  NenapuClient client,
  Asset asset,
  AssetImageSize size,
  String token,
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

    return Image(
      // A new token means a new attempt, so the old error is dropped.
      key: ValueKey(token),
      image: ref.watch(assetImageBuilderProvider)(
        widget.client,
        widget.asset,
        widget.size,
        token,
      ),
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
