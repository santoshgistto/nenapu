import 'package:material_ui/material_ui.dart';

/// Three photo prints fanned out, for when there is nothing of the
/// user's own to show yet. Decoration only.
class Prints extends StatelessWidget {
  const Prints({super.key, this.size = 124});

  /// The side of one print.
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget print(int number, double turn, Offset place) => Align(
      child: Transform.translate(
        offset: place * size,
        child: Transform.rotate(
          angle: turn,
          child: Container(
            width: size,
            height: size,
            padding: EdgeInsets.all(size * 0.045),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(size * 0.11),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x30133734),
                  blurRadius: 20,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(size * 0.075),
              child: Image.asset(
                'assets/prints/$number.webp',
                package: 'nenapu_ui',
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              ),
            ),
          ),
        ),
      ),
    );

    return ExcludeSemantics(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: size * 2.75,
          height: size * 1.3,
          child: Stack(
            children: [
              print(1, -0.157, const Offset(-0.78, 0.04)),
              print(3, 0.157, const Offset(0.78, 0.04)),
              print(2, 0.05, const Offset(0, -0.04)),
            ],
          ),
        ),
      ),
    );
  }
}
