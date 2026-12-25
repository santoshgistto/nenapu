import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import 'backup/backup_controller.dart';
import 'backup/backup_screen.dart' show withThousands;
import 'favorites/favorite_marks.dart';
import 'favorites/favorites_screen.dart';
import 'indexing/index_controller.dart';
import 'people/people.dart';
import 'people/people_screen.dart';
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
  static const sections = [
    Routes.timeline,
    Routes.albums,
    Routes.favorites,
    Routes.people,
  ];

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
    final account = ref.watch(accountProvider);
    final searches = ref.watch(indexSupportedProvider);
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
            selected == FavoritesScreen.tab ||
            selected == PeopleScreen.tab)
          const FrameItem(
            label: 'Favorites',
            icon: Icons.favorite_border,
            selectedIcon: Icons.favorite,
          ),
        if (ref.watch(peopleOfferedProvider) || selected == PeopleScreen.tab)
          const FrameItem(
            label: 'People',
            icon: Icons.people_outline,
            selectedIcon: Icons.people,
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
      onSearch: searches ? () => context.push(Routes.search) : null,
      actions: [
        if (backup.phase != BackupPhase.unsupported)
          _BackupButton(
            waiting: backup.isActive ? backup.waiting : 0,
            onPressed: () => _open(context, Routes.backup),
          ),
        // At the bottom of a wide side bar there is room for the name.
        if (!searches && FrameSize.of(context) == FrameSize.wide)
          _AccountRow(
            account: account,
            selected: selected == null,
            onTap: () => _open(context, Routes.settings),
          )
        else
          IconButton(
            tooltip: 'Settings',
            onPressed: () => _open(context, Routes.settings),
            icon: AccountBadge(account: account),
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

/// Who is signed in, and the way to Settings.
class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.account,
    required this.selected,
    required this.onTap,
  });

  final Account account;

  /// Whether Settings is open.
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: 'Settings',
      child: Material(
        color: selected
            ? theme.colorScheme.surfaceContainerHighest
            : Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                AccountBadge(account: account),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    account.name.isEmpty ? account.email : account.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
