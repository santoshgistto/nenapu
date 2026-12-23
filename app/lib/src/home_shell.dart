import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'backup/backup_controller.dart';
import 'indexing/index_controller.dart';

/// The signed-in frame: the current section above a bottom bar with
/// Photos, Albums and Backup.
///
/// It watches the backup, which both starts it as soon as the app opens
/// and lets the Backup tab show how many photos are still waiting.
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backup = ref.watch(backupControllerProvider);
    // Keeps indexing going on every tab, without redrawing this frame
    // for each photo.
    ref.listen(indexControllerProvider, (_, _) {});
    final waiting = backup.isActive ? backup.waiting : 0;

    Widget withWaiting(Widget icon) => Badge(
      isLabelVisible: waiting > 0,
      label: Text(waiting > 999 ? '999+' : '$waiting'),
      child: icon,
    );

    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (index) => shell.goBranch(
          index,
          // Tapping the current tab again returns to its first screen.
          initialLocation: index == shell.currentIndex,
        ),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.photo_library_outlined),
            selectedIcon: Icon(Icons.photo_library),
            label: 'Photos',
          ),
          const NavigationDestination(
            icon: Icon(Icons.collections_bookmark_outlined),
            selectedIcon: Icon(Icons.collections_bookmark),
            label: 'Albums',
          ),
          NavigationDestination(
            icon: withWaiting(const Icon(Icons.cloud_upload_outlined)),
            selectedIcon: withWaiting(const Icon(Icons.cloud_upload)),
            label: 'Backup',
          ),
        ],
      ),
    );
  }
}
