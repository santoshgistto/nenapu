import 'package:material_ui/material_ui.dart';

import 'frame.dart';
import 'theme.dart';

/// Photos from another time, as an upright picture with a title on it.
class MemoryCard extends StatefulWidget {
  const MemoryCard({
    super.key,
    required this.picture,
    required this.title,
    required this.detail,
    required this.label,
    required this.onTap,
    required this.onHide,
  });

  final Widget picture;

  /// Such as "2 years ago".
  final String title;

  /// Such as "25 December 2024".
  final String detail;

  /// What a screen reader says for all of it.
  final String label;

  final VoidCallback onTap;

  /// Sends it away. Offered in a menu, by its button or a long press.
  final VoidCallback onHide;

  /// How large cards are here. Larger text gets a larger card.
  static Size sizeOf(BuildContext context) {
    final size = FrameSize.of(context) == FrameSize.phone
        ? const Size(148, 196)
        : const Size(176, 224);
    return size *
        (MediaQuery.textScalerOf(context).scale(10) / 10).clamp(1, 1.6);
  }

  @override
  State<MemoryCard> createState() => _MemoryCardState();
}

class _MemoryCardState extends State<MemoryCard> {
  final _menu = GlobalKey<PopupMenuButtonState<void>>();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    return SizedBox.fromSize(
      size: MemoryCard.sizeOf(context),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(NenapuCorners.card),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              container: true,
              button: true,
              label: widget.label,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ExcludeSemantics(child: widget.picture),
                  // Dark enough behind the words and the menu for any
                  // picture.
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0, 0.25, 0.45, 0.75, 1],
                        colors: [
                          Color(0x66000000),
                          Colors.transparent,
                          Colors.transparent,
                          Color(0x99000000),
                          Color(0xCC000000),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 10,
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleMedium?.copyWith(
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            widget.detail,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: widget.onTap,
                      onLongPress: () => _menu.currentState?.showButtonMenu(),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: Material(
                type: MaterialType.transparency,
                child: PopupMenuButton<void>(
                  key: _menu,
                  tooltip: 'Memory options',
                  icon: const Icon(Icons.more_vert, color: Colors.white),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      onTap: widget.onHide,
                      child: const Text("Don't show this again"),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
