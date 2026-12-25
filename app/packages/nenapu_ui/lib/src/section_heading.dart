import 'package:material_ui/material_ui.dart';

import 'photo_grid.dart';

/// Names a group of photos. Opaque, so it can stay in place while the
/// photos scroll under it.
class SectionHeading extends StatelessWidget {
  const SectionHeading(
    this.label, {
    super.key,
    this.detail,
    this.tight = false,
  });

  final String label;

  /// Said more quietly beside it, such as the date next to "Today".
  final String? detail;

  /// Whether another heading follows right beside it.
  final bool tight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: photoMargin,
            end: tight ? 4 : photoMargin,
          ),
          child: Semantics(
            header: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      detail!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
