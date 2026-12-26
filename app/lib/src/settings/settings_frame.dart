import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../home_frame.dart';
import '../indexing/index_controller.dart';
import '../router.dart';
import '../trash/trash.dart';
import 'account.dart';

/// The pages of Settings, as listed beside them in a wide window.
enum SettingsSection {
  account('Your account', Icons.person_outline, Routes.settings),
  accounts('Accounts', Icons.group_outlined, Routes.accounts),
  backup('Backup', Icons.cloud_upload_outlined, Routes.backup),
  search('Search and people', Icons.search, Routes.searchSettings),
  trash('Trash', Icons.delete_outline, Routes.trash),
  about('About', Icons.info_outline, Routes.about);

  const SettingsSection(this.label, this.icon, this.route);

  final String label;
  final IconData icon;
  final String route;
}

/// Around every page of Settings. A phone shows [body] as a screen with a
/// way back; wider windows keep the side bar and list the sections beside
/// it.
class SettingsFrame extends ConsumerWidget {
  const SettingsFrame({
    super.key,
    required this.section,
    this.actions = const [],
    this.selectionBar,
    required this.body,
  });

  final SettingsSection section;
  final List<Widget> actions;

  /// Takes the place of the bar while photos are being chosen.
  final PreferredSizeWidget? selectionBar;
  final Widget body;

  static bool isWide(BuildContext context) =>
      FrameSize.of(context) != FrameSize.phone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!isWide(context)) {
      return Scaffold(
        appBar:
            selectionBar ??
            AppBar(title: Text(section.label), actions: actions),
        body: body,
      );
    }
    final admin = ref.watch(accountProvider).admin;
    final trash = ref.watch(trashOfferedProvider);
    final searches = ref.watch(indexSupportedProvider);
    return HomeFrame(
      onSelected: (index) => context.go(HomeFrame.sections[index]),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Sections(
            selected: section,
            sections: [
              for (final section in SettingsSection.values)
                if (switch (section) {
                  SettingsSection.accounts => admin,
                  SettingsSection.search => searches,
                  SettingsSection.trash => trash,
                  _ => true,
                })
                  section,
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 672),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Scaffold(
                    appBar:
                        selectionBar ??
                        AppBar(
                          automaticallyImplyLeading: false,
                          title: Text(section.label),
                          actions: actions,
                        ),
                    body: body,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Sections extends StatelessWidget {
  const _Sections({required this.selected, required this.sections});

  final SettingsSection selected;
  final List<SettingsSection> sections;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SizedBox(
      width: FrameSize.of(context) == FrameSize.wide ? 256 : 212,
      child: Material(
        type: MaterialType.transparency,
        child: ListView(
          key: const ValueKey('settings sections'),
          padding: const EdgeInsets.all(12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 16),
              child: Text('Settings', style: theme.textTheme.titleLarge),
            ),
            for (final section in sections)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ListTile(
                  selected: section == selected,
                  selectedTileColor: colors.secondaryContainer,
                  selectedColor: colors.onSecondaryContainer,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(NenapuCorners.field),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  horizontalTitleGap: 12,
                  leading: Icon(section.icon),
                  title: Text(section.label),
                  // One page at a time: Back leaves Settings.
                  onTap: () => context.go(section.route),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
