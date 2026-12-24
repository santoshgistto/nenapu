import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// An album as its cover, with its name on the picture.
class AlbumCard extends StatelessWidget {
  const AlbumCard({
    super.key,
    required this.name,
    this.detail,
    this.picture,
    required this.onTap,
  });

  final String name;

  /// Such as "12 photos". Null while it is not known.
  final String? detail;

  /// The cover. An icon takes its place when there is none.
  final Widget? picture;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      container: true,
      button: true,
      label: [name, ?detail].join(', '),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(NenapuCorners.card),
        child: Stack(
          fit: StackFit.expand,
          children: [
            picture ??
                ColoredBox(
                  color: colors.surfaceContainerHighest,
                  child: Icon(
                    Icons.photo_album_outlined,
                    size: 44,
                    color: colors.onSurfaceVariant,
                  ),
                ),
            // Dark enough behind the words for any picture.
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.4, 0.72, 1],
                  colors: [
                    Colors.transparent,
                    Color(0x99000000),
                    Color(0xCC000000),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 11,
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                    if (detail != null)
                      Text(
                        detail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onTap),
            ),
          ],
        ),
      ),
    );
  }
}
