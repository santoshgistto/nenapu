import 'package:material_ui/material_ui.dart';

/// Somebody as a round picture, with their name and how many photos they
/// are in. Without a name there is a button to give one.
class PersonTile extends StatelessWidget {
  const PersonTile({
    super.key,
    required this.name,
    required this.detail,
    required this.picture,
    required this.onTap,
    required this.onAddName,
    this.faded = false,
  });

  /// The side of the round picture.
  static const pictureSize = 92.0;

  /// The height a tile needs at the text size in use.
  static double heightOf(BuildContext context) =>
      pictureSize +
      _nameHeight(context) +
      MediaQuery.textScalerOf(context).scale(20) +
      8;

  /// The same with and without a name, so that the counts line up.
  static double _nameHeight(BuildContext context) =>
      16 + MediaQuery.textScalerOf(context).scale(22);

  /// Empty when nobody has named them yet.
  final String name;

  /// Such as "12 photos".
  final String detail;
  final Widget picture;
  final VoidCallback onTap;
  final VoidCallback onAddName;

  /// For somebody who is hidden and shown all the same.
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      children: [
        Semantics(
          button: true,
          label: '${name.isEmpty ? 'No name' : name}, $detail',
          excludeSemantics: true,
          onTap: onTap,
          child: Opacity(
            opacity: faded ? 0.5 : 1,
            child: Material(
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              color: colors.surfaceContainerHighest,
              child: SizedBox.square(
                dimension: pictureSize,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    picture,
                    Material(
                      type: MaterialType.transparency,
                      child: InkWell(onTap: onTap),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          height: _nameHeight(context),
          child: Center(
            child: name.isEmpty
                ? TextButton(
                    onPressed: onAddName,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text(
                      'Add name',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  )
                : ExcludeSemantics(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
          ),
        ),
        ExcludeSemantics(
          child: Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
