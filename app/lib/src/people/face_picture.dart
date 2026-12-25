import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ai/nenapu_ai.dart' show Rect4;

import '../auth/auth_controller.dart';
import '../library/asset.dart';
import '../library/asset_picture.dart';

/// A face cut out of its photo, filling the space it is given. An icon
/// stands in when there is none to show.
class FacePicture extends ConsumerWidget {
  const FacePicture({super.key, required this.asset, required this.box});

  final Asset? asset;
  final Rect4? box;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asset = this.asset, box = this.box;
    final client = ref.watch(nenapuClientProvider);
    final colors = Theme.of(context).colorScheme;
    final nobody = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Icon(Icons.person_outline, color: colors.onSurfaceVariant),
    );
    if (asset == null || box == null || client == null) return nobody;
    return AssetPicture(
      client: client,
      asset: asset,
      size: faceCopy(asset, box),
      crop: box,
      fallback: nobody,
    );
  }
}

/// The copy a face is cut from: the small one unless the face would be
/// too coarse in it.
AssetImageSize faceCopy(Asset asset, Rect4 box) {
  final long = math.max(asset.width, asset.height);
  final part = long == 0 ? 1 : asset.width / long;
  return box.width * part * 448 < 64
      ? AssetImageSize.preview
      : AssetImageSize.whole;
}

/// The square around a face, in pixels of a picture [width] by [height]:
/// 1.6 times the face, kept within the picture.
Rect faceSquare(Rect4 box, double width, double height) {
  final side = math.min(
    1.6 * math.max(box.width * width, box.height * height),
    math.min(width, height),
  );
  double within(double from, double of) =>
      from.clamp(0.0, math.max(0.0, of - side));
  return Rect.fromLTWH(
    within((box.left + box.width / 2) * width - side / 2, width),
    within((box.top + box.height / 2) * height - side / 2, height),
    side,
    side,
  );
}
