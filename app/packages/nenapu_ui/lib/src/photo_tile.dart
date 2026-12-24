import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// One photo or video in a grid.
///
/// Marks sit on their own dark patch, so they can be read on any photo.
class PhotoTile extends StatelessWidget {
  const PhotoTile({
    super.key,
    required this.picture,
    this.videoLength,
    this.chosen,
    this.note,
    this.onTap,
    this.onLongPress,
  });

  final Widget picture;

  /// "1:15" for a video; null for a photo.
  final String? videoLength;

  /// Whether it is ticked; null when photos are not being chosen.
  final bool? chosen;

  /// Why it cannot be chosen. Dims the picture.
  final String? note;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final length = videoLength;
    final ticked = chosen ?? false;
    final kind = length == null ? 'Photo' : 'Video, $length';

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
                left: 4,
                child: Align(
                  alignment: Alignment.bottomRight,
                  child: _Patch(icon: Icons.play_arrow, text: length),
                ),
              ),
            if (note != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: _Patch(text: note!),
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
            // On top, so the press shows over the picture.
            if (onTap != null || onLongPress != null)
              Material(
                type: MaterialType.transparency,
                child: InkWell(onTap: onTap, onLongPress: onLongPress),
              ),
          ],
        ),
      ),
    );
  }
}

class _Patch extends StatelessWidget {
  const _Patch({this.icon, required this.text});

  final IconData? icon;
  final String text;

  @override
  Widget build(BuildContext context) {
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
