import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// One photo or video in a grid.
///
/// Marks sit on their own dark patch, so they can be read on any photo.
class PhotoTile extends StatefulWidget {
  const PhotoTile({
    super.key,
    required this.picture,
    this.videoLength,
    this.favorite = false,
    this.chosen,
    this.note,
    this.badge,
    this.onTap,
    this.onLongPress,
    this.onChoose,
  });

  final Widget picture;

  /// "1:15" for a video; null for a photo.
  final String? videoLength;

  /// Shows a heart.
  final bool favorite;

  /// Whether it is ticked; null when photos are not being chosen.
  final bool? chosen;

  /// Why it cannot be chosen. Dims the picture.
  final String? note;

  /// Something short to know about it, and how a screen reader says it.
  final ({String text, String spoken})? badge;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Starts choosing with this one. Offered as a tick while a mouse is
  /// over the tile; a finger has [onLongPress].
  final VoidCallback? onChoose;

  @override
  State<PhotoTile> createState() => _PhotoTileState();
}

class _PhotoTileState extends State<PhotoTile> {
  bool _mouseOver = false;

  @override
  Widget build(BuildContext context) {
    final PhotoTile(
      :picture,
      :videoLength,
      :favorite,
      :chosen,
      :note,
      :badge,
      :onTap,
      :onLongPress,
      :onChoose,
    ) = widget;
    final colors = Theme.of(context).colorScheme;
    final length = videoLength;
    final ticked = chosen ?? false;
    final kind = [
      length == null ? 'Photo' : 'Video, $length',
      if (favorite) 'favorite',
      if (badge != null) badge.spoken,
    ].join(', ');

    return Semantics(
      container: true,
      button: onTap != null,
      selected: chosen,
      label: note == null ? kind : '$kind, $note',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(NenapuCorners.tile),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(opacity: note == null ? 1 : 0.4, child: picture),
            if (length != null)
              Positioned(
                right: 4,
                bottom: 4,
                // Clear of the heart.
                left: favorite ? 34 : 4,
                child: Align(
                  alignment: Alignment.bottomRight,
                  child: _Patch(icon: Icons.play_arrow, text: length),
                ),
              ),
            if (favorite)
              const Positioned(
                left: 4,
                bottom: 4,
                child: _Patch(icon: Icons.favorite),
              ),
            if (badge != null)
              Positioned(
                top: 4,
                left: 4,
                // Clear of the tick.
                right: 34,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: _Patch(text: badge.text),
                ),
              ),
            if (note != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: _Patch(text: note),
                ),
              ),
            if (ticked) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: colors.primary, width: 4),
                  borderRadius: BorderRadius.circular(NenapuCorners.tile),
                ),
              ),
              Positioned(
                top: 6,
                right: 6,
                child: CircleAvatar(
                  radius: 12,
                  backgroundColor: colors.primary,
                  child: Icon(Icons.check, size: 16, color: colors.onPrimary),
                ),
              ),
            ],
            if (chosen == false && note == null)
              const Positioned(
                key: ValueKey('not chosen'),
                top: 6,
                right: 6,
                child: _EmptyTick(),
              ),
            // On top, so the press shows over the picture.
            if (onTap != null || onLongPress != null)
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onTap,
                  onLongPress: onLongPress,
                  onHover: onChoose == null
                      ? null
                      : (over) => setState(() => _mouseOver = over),
                ),
              ),
            if (_mouseOver && onChoose != null && chosen == null)
              Positioned(
                top: 0,
                right: 0,
                child: MouseRegion(
                  // Still over the tile while over the tick.
                  onEnter: (_) => setState(() => _mouseOver = true),
                  onExit: (_) => setState(() => _mouseOver = false),
                  child: Tooltip(
                    message: 'Select',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onChoose,
                      child: const Padding(
                        padding: EdgeInsets.all(6),
                        child: _EmptyTick(),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyTick extends StatelessWidget {
  const _EmptyTick();

  @override
  Widget build(BuildContext context) => Container(
    width: 24,
    height: 24,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.black.withValues(alpha: 0.35),
      border: Border.all(color: Colors.white, width: 2),
    ),
  );
}

class _Patch extends StatelessWidget {
  const _Patch({this.icon, this.text});

  final IconData? icon;
  final String? text;

  @override
  Widget build(BuildContext context) {
    final text = this.text;
    // The tile's own label already says this.
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) Icon(icon, size: 14, color: Colors.white),
                if (text != null)
                  Text(
                    text,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
