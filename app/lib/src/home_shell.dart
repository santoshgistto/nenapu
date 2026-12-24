import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import 'backup/backup_controller.dart';
import 'backup/backup_screen.dart' show withThousands;
import 'favorites/favorite_marks.dart';
import 'favorites/favorites_screen.dart';
import 'indexing/index_controller.dart';
import 'router.dart';
import 'settings/account.dart';
import 'settings/account_badge.dart';
import 'tab_taps.dart';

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
    Routes.timeline || Routes.albums || Routes.favorites => false,
    _ when path.startsWith('${Routes.albums}/') => true,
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
    ref.listen(indexControllerProvider, (_, _) {});
    final backup = ref.watch(backupControllerProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;

    // Back leads to Photos first; only from there does it leave the app.
    return PopScope(
      canPop: shell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) shell.goBranch(0);
      },
      child: NenapuFrame(
        items: [
          const FrameItem(
            label: 'Photos',
            icon: Icons.photo_library_outlined,
            selectedIcon: Icons.photo_library,
          ),
          const FrameItem(
            label: 'Albums',
            icon: Icons.collections_bookmark_outlined,
            selectedIcon: Icons.collections_bookmark,
          ),
          if (ref.watch(favoritesOfferedProvider) ||
              shell.currentIndex == FavoritesScreen.tab)
            const FrameItem(
              label: 'Favorites',
              icon: Icons.favorite_border,
              selectedIcon: Icons.favorite,
            ),
        ],
        selected: shell.currentIndex,
        onSelected: (index) {
          // Tapping the current section again returns to its first
          // screen, and to the top of it.
          final again = index == shell.currentIndex;
          shell.goBranch(index, initialLocation: again);
          if (again) ref.read(tabTapsProvider.notifier).again(index);
        },
        logo: Image.asset(
          'assets/logo/wordmark${dark ? '_dark' : ''}.png',
          width: 130,
          height: 32,
          semanticLabel: 'Nenapu',
        ),
        mark: Image.asset(
          'assets/logo/mark${dark ? '_dark' : ''}.png',
          width: 42,
          height: 34,
          semanticLabel: 'Nenapu',
        ),
        searchHint: 'Describe a photo',
        // Search runs a model on the device, so it is offered only
        // where indexing is.
        onSearch: ref.watch(indexSupportedProvider)
            ? () => context.push(Routes.search)
            : null,
        actions: [
          if (backup.phase != BackupPhase.unsupported)
            _BackupButton(waiting: backup.isActive ? backup.waiting : 0),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => context.push(Routes.settings),
            icon: AccountBadge(account: ref.watch(accountProvider)),
          ),
        ],
        showHeader: !_inside,
        child: shell,
      ),
    );
  }
}

/// Opens Backup, and says how much is still waiting.
class _BackupButton extends StatelessWidget {
  const _BackupButton({required this.waiting});

  final int waiting;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: waiting > 0
        ? 'Backup: ${withThousands(waiting)} waiting'
        : 'Backup',
    onPressed: () => context.push(Routes.backup),
    icon: Badge(
      isLabelVisible: waiting > 0,
      label: Text(waiting > 999 ? '999+' : '$waiting'),
      child: const Icon(Icons.cloud_upload_outlined),
    ),
  );
}
