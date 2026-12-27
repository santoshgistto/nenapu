import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_media/nenapu_media.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../library/timeline.dart' show dayLabel;
import '../settings/settings_frame.dart';
import 'backup_controller.dart';
import 'backup_settings.dart';
import 'repair_card.dart';
import 'thousands.dart';

export 'thousands.dart';

/// Turn backup on, see how it is going, and change its settings.
class BackupScreen extends ConsumerWidget {
  const BackupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(backupControllerProvider);
    final settings = ref.watch(backupSettingsProvider).value;
    final controller = ref.read(backupControllerProvider.notifier);
    final settingsController = ref.read(backupSettingsProvider.notifier);

    final showSwitches =
        settings != null &&
        settings.enabled &&
        status.phase != BackupPhase.unsupported;

    return SettingsFrame(
      section: SettingsSection.backup,
      body: PageColumn(
        children: [
          switch (status.phase) {
            BackupPhase.unsupported => const _Intro(
              Message(
                icon: Icons.phone_iphone,
                title: 'Backup runs from the Nenapu app on your phone.',
                body:
                    'Install the app on your phone and turn backup on there. '
                    'Everything it sends appears here.',
              ),
            ),
            BackupPhase.off => _Intro(
              Message(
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
            ),
            BackupPhase.needsPermission => _Intro(
              Message(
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
            ),
            _ => Column(
              children: [
                if (status.phase == BackupPhase.upToDate &&
                    status.total > 0 &&
                    status.failed.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Napi(NapiPose.saved),
                  ),
                _Progress(status: status),
                if (settings != null)
                  RepairCard(
                    status: status,
                    settings: settings,
                    onStart: controller.startCompleting,
                    onClose: controller.closeCompletion,
                  ),
                // Start asks for them as well.
                if (status.locationAllowed == false &&
                    !(settings != null && RepairCard.offers(status, settings)))
                  _LocationHidden(onAllow: controller.allowLocation),
              ],
            ),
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
        ],
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro(this.message);

  final Message message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
    child: message,
  );
}

class _Progress extends StatelessWidget {
  const _Progress({required this.status});

  final BackupStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, icon) = switch (status.phase) {
      BackupPhase.running when status.waiting > 0 || status.total == 0 => (
        'Backing up…',
        Icons.sync,
      ),
      BackupPhase.waitingForWifi => ('Waiting for Wi-Fi', Icons.wifi_off),
      BackupPhase.retrying => (
        'Some items will be tried again soon',
        Icons.schedule,
      ),
      BackupPhase.serverAway => (
        "Your server can't be reached right now",
        Icons.cloud_off_outlined,
      ),
      BackupPhase.serverFull => (
        'Your server has no room left',
        Icons.sd_card_alert_outlined,
      ),
      BackupPhase.needsUpdate => (
        'The app or your server needs an update',
        Icons.system_update_outlined,
      ),
      BackupPhase.sessionEnded => (
        'Sign in again to continue',
        Icons.lock_outline,
      ),
      _ => ('Up to date', Icons.cloud_done_outlined),
    };

    return StatusCard(
      children: [
        Text(
          '${withThousands(status.done)} of '
          '${withThousands(status.total)} backed up',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        LinearProgressIndicator(
          value: status.total == 0 ? 0 : status.done / status.total,
          minHeight: 8,
          borderRadius: BorderRadius.circular(4),
          backgroundColor: theme.colorScheme.surface,
        ),
        StatusLine(icon: icon, text: label),
        if (status.lastGood case final lastGood?)
          StatusLine(
            icon: Icons.history,
            text: 'Last backup: ${dayAndTime(context, lastGood)}',
          ),
        if (status.waiting > 0)
          StatusLine(
            icon: Icons.hourglass_empty,
            text: '${withThousands(status.waiting)} waiting to back up',
          ),
        if (status.permission == LocalPermission.limited)
          const StatusLine(
            icon: Icons.info_outline,
            text: 'Only selected photos will be backed up',
          ),
      ],
    );
  }
}

/// "Today, 14:05", with the time in the phone's own way.
String dayAndTime(BuildContext context, DateTime at) {
  final time = MaterialLocalizations.of(context).formatTimeOfDay(
    TimeOfDay.fromDateTime(at),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '${dayLabel(at, today: clock.now())}, $time';
}

/// The phone keeps back where photos were taken.
class _LocationHidden extends StatelessWidget {
  const _LocationHidden({required this.onAllow});

  final VoidCallback onAllow;

  @override
  Widget build(BuildContext context) => StatusCard(
    children: [
      Text(
        'Locations are not backed up',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      const Text(
        'Android removes the place from each photo it gives to Nenapu. '
        'Allow access to keep your photos as the camera made them.',
      ),
      const SizedBox(height: 12),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(onPressed: onAllow, child: const Text('Allow')),
      ),
    ],
  );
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

    return StatusCard(
      problem: true,
      children: [
        Text(
          "${withThousands(status.failed.length)} couldn't be backed up",
          style: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.onErrorContainer,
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
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.onErrorContainer,
            ),
            child: const Text('Retry'),
          ),
        ),
      ],
    );
  }
}
