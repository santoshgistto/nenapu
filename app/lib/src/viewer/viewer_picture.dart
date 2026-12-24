import 'package:material_ui/material_ui.dart';

import '../api/nenapu_client.dart';
import '../library/asset.dart';
import '../library/asset_picture.dart';

/// An asset's picture filling the viewer.
///
/// The small square already seen in the grid is shown at once, exactly
/// where it belongs in the whole picture, and the large picture appears
/// over it when it has loaded.
class ViewerPicture extends StatelessWidget {
  const ViewerPicture({
    super.key,
    required this.client,
    required this.asset,
    this.heroTag,
  });

  final NenapuClient client;
  final Asset asset;

  /// Ties the picture to the tile it grows from, if there is one.
  final Object? heroTag;

  static const _nothing = SizedBox.shrink();

  Widget _large(BoxFit fit) => AssetPicture(
    client: client,
    asset: asset,
    size: AssetImageSize.preview,
    fit: fit,
    loading: _nothing,
    fallback: _nothing,
  );

  /// The server cuts the small picture from the middle of the large one.
  Widget _small() => Center(
    child: AspectRatio(
      aspectRatio: 1,
      child: AssetPicture(
        client: client,
        asset: asset,
        loading: _nothing,
        fallback: asset.kind == AssetKind.video
            ? _nothing
            : const Center(
                child: Icon(Icons.image_outlined, color: Colors.white54),
              ),
      ),
    ),
  );

  Widget _whilePictureFlies(
    BuildContext context,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext from,
    BuildContext to,
  ) => Stack(fit: StackFit.expand, children: [_small(), _large(BoxFit.cover)]);

  @override
  Widget build(BuildContext context) {
    final tag = heroTag;
    final known = asset.width > 0 && asset.height > 0;
    var small = _small();
    if (tag != null && !MediaQuery.disableAnimationsOf(context)) {
      small = Hero(
        tag: tag,
        createRectTween: (begin, end) => RectTween(begin: begin, end: end),
        flightShuttleBuilder: _whilePictureFlies,
        child: small,
      );
    }
    if (known) {
      small = Center(
        child: AspectRatio(
          aspectRatio: asset.width / asset.height,
          child: small,
        ),
      );
    }

    final page = ModalRoute.of(context)?.animation;
    final large = _large(BoxFit.contain);
    return Stack(
      fit: StackFit.expand,
      children: [
        small,
        if (page == null || tag == null)
          large
        else
          // Kept out of sight while the picture is flying, or there would
          // be two of it.
          AnimatedBuilder(
            animation: page,
            child: large,
            builder: (context, child) =>
                Visibility.maintain(visible: page.isCompleted, child: child!),
          ),
      ],
    );
  }
}
