import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// How something is going, set apart from the settings around it.
class StatusCard extends StatelessWidget {
  const StatusCard({super.key, this.problem = false, required this.children});

  /// Whether it needs the user's attention.
  final bool problem;

  /// Laid out one under the other.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = problem ? colors.onErrorContainer : colors.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Material(
        color: problem ? colors.errorContainer : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(NenapuCorners.card),
        textStyle: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: text),
        child: IconTheme.merge(
          data: IconThemeData(
            size: 18,
            color: problem ? text : colors.onSurfaceVariant,
          ),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

/// An icon and a line of text in a [StatusCard].
class StatusLine extends StatelessWidget {
  const StatusLine({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      children: [
        Icon(icon),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
