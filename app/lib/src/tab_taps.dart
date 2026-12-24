import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Announces a tap on the tab that is already open.
class TabTaps extends Notifier<({int tab, int count})> {
  @override
  ({int tab, int count}) build() => (tab: 0, count: 0);

  void again(int tab) => state = (tab: tab, count: state.count + 1);
}

final tabTapsProvider = NotifierProvider<TabTaps, ({int tab, int count})>(
  TabTaps.new,
);

/// Scrolls this screen's list to the top when its [tab] is tapped again.
/// Call it from build; the list must be the screen's primary one.
void scrollToTopOnTabTap(BuildContext context, WidgetRef ref, int tab) {
  ref.listen(tabTapsProvider, (_, next) {
    if (next.tab != tab) return;
    final controller = PrimaryScrollController.maybeOf(context);
    if (controller == null || !controller.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpTo(0);
    } else {
      controller.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  });
}
