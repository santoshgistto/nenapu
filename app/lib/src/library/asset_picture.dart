import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../api/nenapu_client.dart';
import 'asset.dart';

enum AssetImageSize {
  /// The 300x300 square used in grids.
  thumb,

  /// The screen-sized preview used in the viewer.
  preview,
}

/// Loads an asset's image through the file token.
///
/// Two providers are equal when they show the same asset at the same
/// size, so Flutter's image cache keeps working as tokens come and go.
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
      (token) => switch (size) {
        AssetImageSize.thumb => client.thumbUrl(asset, token),
        AssetImageSize.preview => client.previewUrl(asset, token),
      },
    );
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is AssetImageProvider &&
      other.client.baseUrl == client.baseUrl &&
      other.asset.id == asset.id &&
      other.asset.previewFile == asset.previewFile &&
      other.size == size;

  @override
  int get hashCode =>
      Object.hash(client.baseUrl, asset.id, asset.previewFile, size);
}

/// An asset's picture, or a quiet placeholder when there is none to
/// show (no preview was uploaded, or it could not be loaded).
class AssetPicture extends StatelessWidget {
  const AssetPicture({
    super.key,
    required this.client,
    required this.asset,
    this.size = AssetImageSize.thumb,
    this.fit = BoxFit.cover,
  });

  final NenapuClient client;
  final Asset asset;
  final AssetImageSize size;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    if (!asset.hasPreview) return const _Placeholder();
    return Image(
      image: AssetImageProvider(client, asset, size),
      fit: fit,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) => const _Placeholder(),
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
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
