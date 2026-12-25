import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../backup/backup_screen.dart' show withThousands;
import '../indexing/index_card.dart' show megabytes;
import '../indexing/index_controller.dart';
import '../router.dart';
import 'face_model_source.dart';
import 'people_controller.dart';

const _purpose = 'Find all the photos of a person.';

/// "Group people" in Settings: turn it on, see how far it is. Shows
/// nothing where photos cannot be looked at.
class PeopleCard extends ConsumerWidget {
  const PeopleCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(faceScanProvider);
    if (status.phase == IndexPhase.unsupported) return const SizedBox.shrink();
    final enabled = ref.watch(peopleEnabledProvider).value;
    final theme = Theme.of(context);
    final on = enabled == true;
    final size = megabytes(FaceModelSource.bytes);

    final counts =
        '${withThousands(status.indexed)} of '
        '${withThousands(status.total)} photos';
    final detail = switch (status.phase) {
      IndexPhase.downloading =>
        'Downloading the models: ${megabytes(status.received)} of $size MB',
      IndexPhase.preparing => 'Getting ready…',
      IndexPhase.running => 'Looking for people: $counts',
      IndexPhase.waitingForWifi =>
        status.total == 0 ? 'Waiting for Wi-Fi' : '$counts · Waiting for Wi-Fi',
      IndexPhase.waitingForTurn => '$counts · Waiting for the search index',
      IndexPhase.sessionEnded => 'Sign in again to continue',
      IndexPhase.serverTooOld => 'Update your server to use this',
      IndexPhase.failed => status.error ?? 'Stopped looking for people.',
      IndexPhase.upToDate => counts,
      _ => _purpose,
    };
    final progress = switch (status.phase) {
      IndexPhase.downloading => status.received / FaceModelSource.bytes,
      IndexPhase.running when status.total > 0 => status.indexed / status.total,
      _ => null,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          title: const Text('Group people'),
          subtitle: Text(on ? detail : _purpose),
          value: on,
          onChanged: enabled == null
              ? null
              : (value) =>
                    value ? _turnOn(context, ref) : _turnOff(context, ref),
        ),
        if (on && progress != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 24, 8),
            child: LinearProgressIndicator(value: progress),
          ),
        if (on && status.skipped > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 24, 8),
            child: Text(
              status.skipped == 1
                  ? '1 could not be read and was left out'
                  : '${withThousands(status.skipped)} could not be read and '
                        'were left out',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (on && status.phase == IndexPhase.failed)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 24, 8),
            child: OutlinedButton(
              onPressed: ref.read(faceScanProvider.notifier).evaluate,
              child: const Text('Try again'),
            ),
          ),
        if (on)
          ListTile(
            title: const Text('Test report'),
            subtitle: const Text('Check speed and groups on this phone'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(Routes.testReport),
          ),
      ],
    );
  }

  Future<void> _turnOn(BuildContext context, WidgetRef ref) async {
    final setting = ref.read(peopleEnabledProvider.notifier);
    final confirmed = await askToConfirm(
      context,
      title: 'Group people?',
      message:
          'Nenapu downloads ${megabytes(FaceModelSource.bytes)} MB once, then '
          'looks for faces in each photo on this phone while the app is open. '
          'What it learns about them is stored on your own server and '
          'nowhere else.',
      confirm: 'Turn on',
    );
    if (confirmed) await setting.set(true);
  }

  Future<void> _turnOff(BuildContext context, WidgetRef ref) async {
    final setting = ref.read(peopleEnabledProvider.notifier);
    final scan = ref.read(faceScanProvider.notifier);
    final delete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stop grouping people?'),
        scrollable: true,
        content: const Text(
          'You can keep the people found so far, or delete everything Nenapu '
          'knows about faces, names included. Deleting is for your whole '
          'account and cannot be undone. Your photos stay.\n\n'
          'If this is still on in Nenapu on another phone, that phone starts '
          'looking again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Delete all'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep'),
          ),
        ],
      ),
    );
    if (delete == null) return;
    if (!delete) return setting.set(false);
    final deleted = await scan.deleteEverything();
    if (!context.mounted) return;
    showNotice(
      context,
      deleted
          ? 'All face data was deleted.'
          : "It is off, but the face data couldn't be deleted. Turn it on and "
                'off again to retry.',
    );
  }
}
