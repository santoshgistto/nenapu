import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

/// The layout of the screens around the app: signing in, setting up and
/// what comes right after. One column on a phone; in a wide window the
/// pictures take one side and [child] the other.
class EntryLayout extends StatelessWidget {
  const EntryLayout({
    super.key,
    required this.child,
    this.pose = NapiPose.welcome,
    this.napiOnPhone = false,
  });

  final Widget child;

  /// What Napi does next to [child].
  final NapiPose pose;

  /// Shows Napi on a phone too, where there is room.
  final bool napiOnPhone;

  static bool isWide(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    return window.width >= 900 && window.height >= 480;
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final content = SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(wide ? 40 : 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Not where they would push the button out of view.
                if (!wide &&
                    napiOnPhone &&
                    MediaQuery.sizeOf(context).height >= 720) ...[
                  Center(child: Napi(pose)),
                  const SizedBox(height: 16),
                ],
                if (!wide) ...[const _Logo(), const SizedBox(height: 12)],
                child,
              ],
            ),
          ),
        ),
      ),
    );
    return Scaffold(
      body: wide
          ? Row(
              children: [
                Expanded(child: _PictureSide(pose)),
                Expanded(child: content),
              ],
            )
          : content,
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Image.asset(
      Theme.of(context).brightness == Brightness.dark
          ? 'assets/logo/wordmark_dark.png'
          : 'assets/logo/wordmark.png',
      width: 130,
      height: 32,
      semanticLabel: 'Nenapu',
    ),
  );
}

class _PictureSide extends StatelessWidget {
  const _PictureSide(this.pose);

  final NapiPose pose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 0, 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.secondaryContainer,
          borderRadius: BorderRadius.circular(NenapuCorners.panel),
        ),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Logo(),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, room) => Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _NapiOnPrints(
                            pose: pose,
                            size: (room.maxWidth / 3)
                                .clamp(100, 180)
                                .toDouble(),
                          ),
                          const SizedBox(height: 36),
                          Text(
                            'Your photos, on your own server',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              color: colors.onSecondaryContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // As much as the logo above, so the pictures are in the middle.
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}

/// Napi standing on the pictures.
class _NapiOnPrints extends StatelessWidget {
  const _NapiOnPrints({required this.pose, required this.size});

  final NapiPose pose;

  /// The side of one print.
  final double size;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.topCenter,
    children: [
      // Where the top edge of the middle print meets its feet.
      Padding(
        padding: EdgeInsets.only(top: size * 0.96),
        child: Prints(size: size),
      ),
      Napi(pose, width: size * 1.5),
    ],
  );
}
