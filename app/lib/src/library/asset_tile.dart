import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/nenapu_client.dart';
import '../router.dart';
import 'asset.dart';
import 'asset_picture.dart';
import 'timeline.dart';

/// The photos a viewer was opened from, so it can swipe through the same
/// ones and return to the right tile.
class AssetSource {
  const AssetSource({required this.name, required this.assets});

  /// Tells one grid from another: the same photo can be in several.
  final String name;

  /// In the order they are shown.
  final List<Asset> assets;

  /// Ties a tile to its picture in the viewer.
  Object heroTag(Asset asset) => (name, asset.id);
}

/// One photo or video in a grid. Tapping opens it in the viewer.
class AssetTile extends StatelessWidget {
  const AssetTile({
    super.key,
    required this.asset,
    required this.client,
    required this.source,
    this.onLongPress,
    this.onDeleted,
  });

  final Asset asset;
  final NenapuClient client;

  /// The grid this tile is in.
  final AssetSource source;

  final VoidCallback? onLongPress;

  /// Called when a photo was deleted in the viewer this tile opened.
  final VoidCallback? onDeleted;

  Future<void> _open(BuildContext context) async {
    final deleted = await context.push<bool>(
      Routes.asset(asset.id),
      extra: source,
    );
    if (deleted ?? false) onDeleted?.call();
  }

  @override
  Widget build(BuildContext context) {
    final isVideo = asset.kind == AssetKind.video;
    return Semantics(
      button: true,
      label: isVideo ? 'Video' : 'Photo',
      child: Stack(
        key: ValueKey('tile-${asset.id}'),
        fit: StackFit.expand,
        children: [
          Hero(
            tag: source.heroTag(asset),
            child: AssetPicture(client: client, asset: asset),
          ),
          if (isVideo)
            Positioned(
              right: 4,
              bottom: 4,
              child: _DurationBadge(asset.duration),
            ),
          // On top, so the press shows over the picture.
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => _open(context),
              onLongPress: onLongPress,
            ),
          ),
        ],
      ),
    );
  }
}

class _DurationBadge extends StatelessWidget {
  const _DurationBadge(this.duration);

  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.play_arrow, size: 14, color: Colors.white),
            Text(
              formatDuration(duration),
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
