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

/// The [NenapuFrame] with the sections of the app and the buttons at the
/// top.
class HomeFrame extends ConsumerWidget {
  const HomeFrame({
    super.key,
    this.selected,
    required this.onSelected,
    this.showHeader = true,
    required this.child,
  });

  /// Where each section starts.
  static const sections = [Routes.timeline, Routes.albums, Routes.favorites];

  /// Null in Settings, which is none of the [sections].
  final int? selected;
  final ValueChanged<int> onSelected;

  /// See [NenapuFrame.showHeader].
  final bool showHeader;
  final Widget child;

  /// Opens a page of Settings over the section, or in place of the one
  /// already open.
  void _open(BuildContext context, String page) =>
      selected == null ? context.go(page) : context.push<void>(page).ignore();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backup = ref.watch(backupControllerProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return NenapuFrame(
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
            selected == FavoritesScreen.tab)
          const FrameItem(
            label: 'Favorites',
            icon: Icons.favorite_border,
            selectedIcon: Icons.favorite,
          ),
      ],
      selected: selected,
      onSelected: onSelected,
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
          _BackupButton(
            waiting: backup.isActive ? backup.waiting : 0,
            onPressed: () => _open(context, Routes.backup),
          ),
        IconButton(
          tooltip: 'Settings',
          onPressed: () => _open(context, Routes.settings),
          icon: AccountBadge(account: ref.watch(accountProvider)),
        ),
      ],
      showHeader: showHeader,
      child: child,
    );
  }
}

/// Opens Backup, and says how much is still waiting.
class _BackupButton extends StatelessWidget {
  const _BackupButton({required this.waiting, required this.onPressed});

  final int waiting;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: waiting > 0
        ? 'Backup: ${withThousands(waiting)} waiting'
        : 'Backup',
    onPressed: onPressed,
    icon: Badge(
      isLabelVisible: waiting > 0,
      label: Text(waiting > 999 ? '999+' : '$waiting'),
      child: const Icon(Icons.cloud_upload_outlined),
    ),
  );
}
