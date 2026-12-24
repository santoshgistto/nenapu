import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../api/nenapu_client.dart';
import '../favorites/favorite_marks.dart';
import '../router.dart';
import 'asset.dart';
import 'asset_picture.dart';
import 'selection.dart';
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
class AssetTile extends ConsumerWidget {
  const AssetTile({
    super.key,
    required this.asset,
    required this.client,
    required this.source,
    this.selection,
    this.onDeleted,
  });

  final Asset asset;
  final NenapuClient client;

  /// The grid this tile is in.
  final AssetSource source;

  /// Lets photos be ticked, with a long press or the mouse to start.
  final Selection? selection;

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
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = this.selection;
    final choosing = selection != null && selection.isActive;
    final choose = selection == null ? null : () => selection.toggle(asset.id);
    return PhotoTile(
      key: ValueKey('tile-${asset.id}'),
      picture: Hero(
        tag: source.heroTag(asset),
        child: AssetPicture(client: client, asset: asset),
      ),
      videoLength: asset.kind == AssetKind.video
          ? formatDuration(asset.duration)
          : null,
      favorite: ref.watch(
        favoriteMarksProvider.select((marks) => marks.of(asset) ?? false),
      ),
      chosen: choosing ? selection.contains(asset.id) : null,
      onTap: choosing ? choose : () => _open(context),
      onLongPress: choose,
      onChoose: choose,
    );
  }
}
