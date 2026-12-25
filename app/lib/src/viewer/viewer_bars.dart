import 'package:material_ui/material_ui.dart';

import '../library/asset.dart';
import '../library/timeline.dart';

/// "9 March 2024, 10:05", as it was where the viewer is.
String assetDateTime(Asset asset) {
  final when = asset.sortDate.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  // A date far from today, so it is always written out.
  final date = dayLabel(when, today: DateTime(1900));
  return '$date, ${two(when.hour)}:${two(when.minute)}';
}

/// Something to do with the photo on screen.
class ViewerAction {
  const ViewerAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.busy = false,
    this.color = Colors.white,
    String? hint,
  }) : hint = hint ?? label;

  /// Written under the icon.
  final String label;

  /// What pressing it does, for the tooltip and screen readers.
  final String hint;
  final IconData icon;
  final VoidCallback onPressed;

  /// Shows a circle in place of the icon until it is ready.
  final bool busy;
  final Color color;
}

/// The way back and the date, over the top of the photo.
class ViewerTopBar extends StatelessWidget {
  const ViewerTopBar({
    super.key,
    required this.onBack,
    this.asset,
    this.actions = const [],
  });

  final VoidCallback onBack;
  final Asset? asset;

  /// In wide windows, and where there is no room for them at the bottom.
  final List<ViewerAction> actions;

  @override
  Widget build(BuildContext context) {
    final asset = this.asset;
    return _Shade(
      from: Alignment.topCenter,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 24),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Back',
                color: Colors.white,
                icon: const Icon(Icons.arrow_back),
                onPressed: onBack,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: asset == null
                    ? const SizedBox.shrink()
                    : Text(
                        assetDateTime(asset),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(color: Colors.white),
                      ),
              ),
              for (final action in actions)
                IconButton(
                  tooltip: action.hint,
                  color: action.color,
                  icon: _icon(action),
                  onPressed: action.busy ? null : action.onPressed,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The actions, within reach of a thumb.
class ViewerBottomBar extends StatelessWidget {
  const ViewerBottomBar({super.key, required this.actions});

  final List<ViewerAction> actions;

  @override
  Widget build(BuildContext context) => _Shade(
    from: Alignment.bottomCenter,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 20, 8, 6),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Row(
              children: [
                for (final action in actions)
                  Expanded(child: _BottomAction(action: action)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _BottomAction extends StatelessWidget {
  const _BottomAction({required this.action});

  final ViewerAction action;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      enabled: !action.busy,
      child: Tooltip(
        message: action.hint,
        child: InkWell(
          onTap: action.busy ? null : action.onPressed,
          borderRadius: BorderRadius.circular(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                _icon(action),
                const SizedBox(height: 4),
                // The tooltip already says it.
                ExcludeSemantics(
                  child: Text(
                    action.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _icon(ViewerAction action) => action.busy
    ? const SizedBox.square(
        dimension: 24,
        child: Padding(
          padding: EdgeInsets.all(2),
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
        ),
      )
    : Icon(action.icon, color: action.color);

/// Darkens the edge of the photo, so white can be read on any of them.
class _Shade extends StatelessWidget {
  const _Shade({required this.from, required this.child});

  final Alignment from;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: from,
        end: -from,
        stops: const [0, 0.6, 1],
        colors: const [
          Color(0xCC000000),
          Color(0x99000000),
          Colors.transparent,
        ],
      ),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

/// Goes to the photo on one side, for a mouse.
class ViewerTurnButton extends StatelessWidget {
  const ViewerTurnButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton.filled(
    tooltip: label,
    style: IconButton.styleFrom(
      backgroundColor: Colors.black54,
      foregroundColor: Colors.white,
      minimumSize: const Size.square(48),
    ),
    icon: Icon(icon),
    onPressed: onPressed,
  );
}
