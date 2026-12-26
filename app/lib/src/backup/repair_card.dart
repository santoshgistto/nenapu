import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import 'backup_controller.dart';
import 'backup_settings.dart';
import 'backup_store.dart';
import 'thousands.dart';

/// Offers to complete what was backed up earlier, shows how far that is,
/// and at the end what came of it. Nothing when there is nothing to say.
class RepairCard extends StatelessWidget {
  const RepairCard({
    super.key,
    required this.status,
    required this.settings,
    required this.onStart,
    required this.onClose,
  });

  final BackupStatus status;
  final BackupSettings settings;
  final VoidCallback onStart;
  final VoidCallback onClose;

  /// Whether the card waits for the user to start.
  static bool offers(BackupStatus status, BackupSettings settings) =>
      status.repair.toCheck > 0 && status.canComplete && !settings.completing;

  @override
  Widget build(BuildContext context) {
    final counts = status.repair;
    final title = Theme.of(context).textTheme.titleMedium;

    if (counts.toCheck == 0) {
      if (!settings.completing || settings.completionSeen) {
        return const SizedBox.shrink();
      }
      return StatusCard(
        children: [
          Text('Your backup is complete', style: title),
          const SizedBox(height: 8),
          Text(repairSummary(counts)),
          const SizedBox(height: 12),
          _Action(label: 'Close', onPressed: onClose),
        ],
      );
    }
    if (!status.canComplete) return const SizedBox.shrink();

    if (offers(status, settings)) {
      return StatusCard(
        children: [
          Text('Complete your backup', style: title),
          const SizedBox(height: 8),
          Text(
            'Photos backed up so far are missing where they were taken, and '
            'some have the wrong date. ${withThousands(counts.toCheck)} to '
            'check. Keep them on this phone until this is done.',
          ),
          const SizedBox(height: 12),
          _Action(label: 'Start', onPressed: onStart),
        ],
      );
    }

    final checked = counts.total - counts.toCheck;
    return StatusCard(
      children: [
        Text('Completing your backup', style: title),
        const SizedBox(height: 8),
        Text(
          '${withThousands(checked)} of ${withThousands(counts.total)} '
          'checked. Keep your photos on this phone until this is done.',
        ),
        const SizedBox(height: 12),
        LinearProgressIndicator(
          value: checked / counts.total,
          minHeight: 8,
          borderRadius: BorderRadius.circular(4),
          backgroundColor: Theme.of(context).colorScheme.surface,
        ),
      ],
    );
  }
}

/// "612 completed, 121 dates corrected, 5 no longer on this phone."
String repairSummary(RepairCounts counts) {
  final parts = [
    for (final (count, one, many) in [
      (counts.completed, 'completed', 'completed'),
      (counts.dated, 'date corrected', 'dates corrected'),
      (counts.previewed, 'preview added', 'previews added'),
      (counts.gone, 'no longer on this phone', 'no longer on this phone'),
      (counts.refused, 'left as it was', 'left as they were'),
    ])
      if (count > 0) '${withThousands(count)} ${count == 1 ? one : many}',
  ];
  return parts.isEmpty ? 'Nothing was missing.' : '${parts.join(', ')}.';
}

class _Action extends StatelessWidget {
  const _Action({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: FilledButton.tonal(onPressed: onPressed, child: Text(label)),
  );
}
