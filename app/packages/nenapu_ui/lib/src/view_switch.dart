import 'package:material_ui/material_ui.dart';

/// Chooses one of a few ways to show the same thing.
class ViewSwitch<T extends Object> extends StatelessWidget {
  const ViewSwitch({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  /// Each with its name, in order.
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  // Shrinks rather than cutting a name off on a narrow window.
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: SegmentedButton<T>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        side: BorderSide.none,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      ),
      segments: [
        for (final MapEntry(:key, :value) in options.entries)
          ButtonSegment(value: key, label: Text(value)),
      ],
      selected: {selected},
      onSelectionChanged: (chosen) => onSelected(chosen.single),
    ),
  );
}
