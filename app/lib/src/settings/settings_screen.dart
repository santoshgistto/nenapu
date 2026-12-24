import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../auth/auth_controller.dart';
import '../backup/backup_controller.dart';
import '../backup/backup_screen.dart' show withThousands;
import '../indexing/index_card.dart';
import '../router.dart';
import 'account.dart';
import 'account_badge.dart';
import 'own_account.dart';

/// The account, what the app does in the background, and signing out.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final account = ref.watch(accountProvider);
    final auth = ref.watch(authControllerProvider);
    final backup = ref.watch(backupControllerProvider);
    final onThisDevice = backup.phase != BackupPhase.unsupported;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: PageColumn(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: Row(
              children: [
                AccountBadge(account: account, size: 54),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account.name.isEmpty ? account.email : account.name,
                        style: theme.textTheme.titleMedium,
                      ),
                      for (final line in [
                        if (account.name.isNotEmpty) account.email,
                        if (auth is SignedIn) auth.serverUrl,
                      ])
                        Text(
                          line,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.badge_outlined),
            title: const Text('Name'),
            subtitle: account.name.isEmpty ? null : Text(account.name),
            onTap: () => changeOwnName(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.key_outlined),
            title: const Text('Password'),
            onTap: () => changeOwnPassword(context, ref),
          ),
          if (account.admin)
            ListTile(
              leading: const Icon(Icons.group_outlined),
              title: const Text('Accounts'),
              subtitle: const Text('Who may use this server'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(Routes.accounts),
            ),
          const Divider(height: 32),
          ListTile(
            leading: const Icon(Icons.cloud_upload_outlined),
            title: const Text('Backup'),
            subtitle: Text(switch (backup.phase) {
              BackupPhase.unsupported =>
                'Runs from the Nenapu app on your phone',
              BackupPhase.off => 'Off',
              BackupPhase.needsPermission => 'Needs access to your photos',
              _ =>
                '${withThousands(backup.done)} of '
                    '${withThousands(backup.total)} backed up',
            }),
            trailing: onThisDevice ? const Icon(Icons.chevron_right) : null,
            onTap: onThisDevice ? () => context.push(Routes.backup) : null,
          ),
          const IndexCard(),
          const Divider(height: 32),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Licences'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                showLicensePage(context: context, applicationName: 'Nenapu'),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: () => _signOut(context, ref),
          ),
        ],
      ),
    );
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final confirmed = await askToConfirm(
      context,
      message: 'Sign out of Nenapu? Backup stops until you sign in again.',
      confirm: 'Sign out',
    );
    if (confirmed) {
      await ref.read(authControllerProvider.notifier).signOut();
    }
  }
}
