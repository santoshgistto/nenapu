import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'home_frame.dart';
import 'indexing/index_controller.dart';
import 'people/people_controller.dart';
import 'router.dart';
import 'tab_taps.dart';
import 'trash/trash.dart';

/// The signed-in frame around the sections of the app.
///
/// It watches the backup, which both starts it as soon as the app opens
/// and lets the header show how many photos are still waiting.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  late final GoRouter _router = ref.read(routerProvider);

  /// Whether the section shows a page inside it, such as one album.
  bool _inside = false;

  @override
  void initState() {
    super.initState();
    _router.routerDelegate.addListener(_onRoute);
    _inside = _isInside(_router.state.uri.path) ?? false;
  }

  @override
  void dispose() {
    _router.routerDelegate.removeListener(_onRoute);
    super.dispose();
  }

  /// Null for a screen above the frame, which leaves it as it was.
  static bool? _isInside(String path) => switch (path) {
    Routes.timeline ||
    Routes.albums ||
    Routes.favorites ||
    Routes.people => false,
    _ when path.startsWith('${Routes.albums}/') => true,
    _ when path.startsWith('${Routes.people}/') => true,
    _ => null,
  };

  void _onRoute() {
    final inside = _isInside(_router.state.uri.path);
    if (inside == null || inside == _inside) return;
    // The router can announce a change while the page is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _inside = inside);
    });
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    // Keeps indexing going on every tab, without redrawing this frame
    // for each photo.
    ref
      ..listen(indexControllerProvider, (_, _) {})
      ..listen(faceScanProvider, (_, _) {})
      // Known by the time something is deleted.
      ..listen(trashProvider, (_, _) {});

    // Back leads to Photos first; only from there does it leave the app.
    return PopScope(
      canPop: shell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) shell.goBranch(0);
      },
      child: HomeFrame(
        selected: shell.currentIndex,
        onSelected: (index) {
          // Tapping the current section again returns to its first
          // screen, and to the top of it.
          final again = index == shell.currentIndex;
          shell.goBranch(index, initialLocation: again);
          if (again) ref.read(tabTapsProvider.notifier).again(index);
        },
        showHeader: !_inside,
        child: shell,
      ),
    );
  }
}
