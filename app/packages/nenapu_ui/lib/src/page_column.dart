import 'package:material_ui/material_ui.dart';

/// Settings and text one under the other, scrolling, and kept to a
/// readable width in the middle of a wide window.
class PageColumn extends StatelessWidget {
  const PageColumn({super.key, required this.children});

  final List<Widget> children;

  static const _maxWidth = 640.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final spare = (constraints.maxWidth - _maxWidth) / 2;
      return ListView(
        padding: EdgeInsets.symmetric(
          horizontal: spare > 0 ? spare : 0,
          vertical: 8,
        ),
        children: children,
      );
    },
  );
}
