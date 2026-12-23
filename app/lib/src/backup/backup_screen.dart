import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../ai_spike/spike_screen.dart';
import '../auth/auth_controller.dart';
import '../indexing/index_card.dart';
import 'backup_controller.dart';
import 'backup_settings.dart';
import 'local_library.dart';

/// 5310 as "5,310".
String withThousands(int number) {
  final digits = number.abs().toString();
  final out = StringBuffer(number < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

/// The Backup tab: turn backup on, see how it is going, change its
/// settings, and sign out.
class BackupScreen extends ConsumerWidget {
  const BackupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(backupControllerProvider);
    final settings = ref.watch(backupSettingsProvider).value;
    final auth = ref.watch(authControllerProvider);
    final controller = ref.read(backupControllerProvider.notifier);
    final settingsController = ref.read(backupSettingsProvider.notifier);

    final showSwitches =
        settings != null &&
        settings.enabled &&
        status.phase != BackupPhase.unsupported;

    return Scaffold(
      // Long press opens the throwaway model test (see ai_spike).
      appBar: AppBar(
        title: GestureDetector(
          onLongPress: kIsWeb ? null : () => openSpikeScreen(context),
          child: const Text('Backup'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          switch (status.phase) {
            BackupPhase.unsupported => const _Intro(
              icon: Icons.phone_iphone,
              title: 'Backup runs from the Nenapu app on your phone.',
              body:
                  'Install the app on your phone and turn backup on there. '
                  'Everything it sends appears here.',
            ),
            BackupPhase.off => _Intro(
              icon: Icons.cloud_upload_outlined,
              title: "Back up this phone's photos to your server",
              body:
                  'Photos and videos are copied to your own Nenapu server. '
                  'Nothing on this phone is changed or deleted.',
              action: FilledButton(
                onPressed: settings == null
                    ? null
                    : () => settingsController.change(
                        (s) => s.copyWith(enabled: true),
                      ),
                child: const Text('Turn on backup'),
              ),
            ),
            BackupPhase.needsPermission => _Intro(
              icon: Icons.lock_outline,
              title: 'Nenapu needs access to your photos to back them up.',
              body:
                  'Allow access to photos and videos in Settings, then come '
                  'back here.',
              action: FilledButton(
                onPressed: controller.openSettings,
                child: const Text('Open Settings'),
              ),
              secondary: TextButton(
                onPressed: controller.evaluate,
                child: const Text('Check again'),
              ),
            ),
            _ => _Progress(status: status),
          },
          if (status.failed.isNotEmpty)
            _Failed(status: status, onRetry: controller.retryFailed),
          if (showSwitches) ...[
            const Divider(height: 32),
            SwitchListTile(
              title: const Text('Back up photos and videos'),
              value: settings.enabled,
              onChanged: (value) =>
                  settingsController.change((s) => s.copyWith(enabled: value)),
            ),
            SwitchListTile(
              title: const Text('Use Wi-Fi only'),
              subtitle: const Text('Mobile data is not used for backup.'),
              value: settings.wifiOnly,
              onChanged: (value) =>
                  settingsController.change((s) => s.copyWith(wifiOnly: value)),
            ),
            SwitchListTile(
              title: const Text('Include videos'),
              value: settings.includeVideos,
              onChanged: (value) => settingsController.change(
                (s) => s.copyWith(includeVideos: value),
              ),
            ),
          ],
          const IndexCard(),
          const Divider(height: 32),
          if (auth is SignedIn)
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: const Text('Server'),
              subtitle: Text(auth.serverUrl),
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: const Text(
          'Sign out of Nenapu? Backup stops until you sign in again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(authControllerProvider.notifier).signOut();
    }
  }
}

class _Intro extends StatelessWidget {
  const _Intro({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.secondary,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;
  final Widget? secondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
      child: Column(
        children: [
          Icon(icon, size: 56, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            body,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 24), action!],
          if (secondary != null) ...[const SizedBox(height: 8), secondary!],
        ],
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.status});

  final BackupStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, icon) = switch (status.phase) {
      BackupPhase.running => ('Backing up…', Icons.sync),
      BackupPhase.waitingForWifi => ('Waiting for Wi-Fi', Icons.wifi_off),
      BackupPhase.retrying => (
        'Some items will be tried again soon',
        Icons.schedule,
      ),
      BackupPhase.sessionEnded => (
        'Sign in again to continue',
        Icons.lock_outline,
      ),
      _ => ('Up to date', Icons.cloud_done_outlined),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${withThousands(status.done)} of '
            '${withThousands(status.total)} backed up',
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: status.total == 0 ? 0 : status.done / status.total,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(child: Text(label)),
            ],
          ),
          if (status.waiting > 0) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.hourglass_empty,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${withThousands(status.waiting)} waiting to back up',
                  ),
                ),
              ],
            ),
          ],
          if (status.permission == LocalPermission.limited) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.info_outline,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Only selected photos will be backed up'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.status, required this.onRetry});

  final BackupStatus status;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The same reason usually repeats; show each once with its count.
    final reasons = <String, int>{};
    for (final item in status.failed) {
      final reason = item.error ?? 'Unknown problem.';
      reasons[reason] = (reasons[reason] ?? 0) + 1;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "${withThousands(status.failed.length)} couldn't be backed up",
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          const SizedBox(height: 8),
          for (final entry in reasons.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(entry.key)),
                  if (entry.value > 1) Text('× ${withThousands(entry.value)}'),
                ],
              ),
            ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}
