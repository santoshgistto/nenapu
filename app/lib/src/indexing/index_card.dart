import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ai/nenapu_ai.dart';

import '../backup/backup_screen.dart' show withThousands;
import 'index_controller.dart';

/// The model's download size in whole megabytes.
int get _modelMegabytes => megabytes(ModelCatalog.image.bytes);

int megabytes(int bytes) => (bytes / 1000000).round();

/// The search index on the Backup tab: turn it on, see how far it is.
/// Shows nothing where indexing cannot run.
class IndexCard extends ConsumerWidget {
  const IndexCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(indexControllerProvider);
    if (status.phase == IndexPhase.unsupported) return const SizedBox.shrink();
    final enabled = ref.watch(indexEnabledProvider).value;
    final theme = Theme.of(context);
    final on = enabled == true;

    final counts =
        '${withThousands(status.indexed)} of '
        '${withThousands(status.total)} photos';
    final detail = switch (status.phase) {
      IndexPhase.downloading =>
        'Downloading the model: ${megabytes(status.received)} of '
            '$_modelMegabytes MB',
      IndexPhase.preparing => 'Getting ready…',
      IndexPhase.running => 'Indexing: $counts',
      IndexPhase.waitingForWifi =>
        status.total == 0 ? 'Waiting for Wi-Fi' : '$counts · Waiting for Wi-Fi',
      IndexPhase.sessionEnded => 'Sign in again to continue',
      IndexPhase.failed => status.error ?? 'Indexing stopped.',
      IndexPhase.upToDate => counts,
      _ => 'Find photos by describing what is in them.',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 32),
        SwitchListTile(
          title: const Text('Search index'),
          subtitle: Text(
            on ? detail : 'Find photos by describing what is in them.',
          ),
          value: on,
          onChanged: enabled == null
              ? null
              : (value) => _toggle(context, ref, value),
        ),
        if (on && status.phase == IndexPhase.downloading)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 24, 8),
            child: LinearProgressIndicator(
              value: status.received / ModelCatalog.image.bytes,
            ),
          ),
        if (on && status.phase == IndexPhase.running)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 24, 8),
            child: LinearProgressIndicator(
              value: status.total == 0 ? 0 : status.indexed / status.total,
            ),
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
              onPressed: ref.read(indexControllerProvider.notifier).evaluate,
              child: const Text('Try again'),
            ),
          ),
      ],
    );
  }

  Future<void> _toggle(BuildContext context, WidgetRef ref, bool value) async {
    final setting = ref.read(indexEnabledProvider.notifier);
    if (!value) return setting.set(false);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Turn on the search index?'),
        content: Text(
          'Nenapu downloads a $_modelMegabytes MB model once, then looks at '
          'each photo on this phone while the app is open. Your photos are '
          'not sent anywhere new.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Turn on'),
          ),
        ],
      ),
    );
    if (confirmed == true) await setting.set(true);
  }
}
