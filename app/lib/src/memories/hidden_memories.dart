import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../auth/auth_controller.dart';
import 'memories.dart';
import 'memories_repository.dart';

/// How many memories were sent away.
final hiddenMemoriesProvider = FutureProvider.autoDispose<int>(
  (ref) async => ref.watch(nenapuClientProvider) == null
      ? 0
      : ref.watch(memoriesRepositoryProvider).hidden(),
  retry: (_, _) => null,
);

/// Brings back memories that were sent away. Nothing when none were.
class HiddenMemoriesTile extends ConsumerWidget {
  const HiddenMemoriesTile({super.key});

  Future<void> _show(BuildContext context, WidgetRef ref) async {
    final memories = ref.read(memoriesProvider.notifier);
    final sure = await askToConfirm(
      context,
      message: 'Show every memory again that you sent away?',
      confirm: 'Show again',
    );
    if (!sure) return;
    try {
      await ref.read(memoriesRepositoryProvider).showAll();
    } on Object {
      if (context.mounted) {
        showNotice(context, "Couldn't bring them back. Try again.");
      }
      return;
    }
    ref.invalidate(hiddenMemoriesProvider);
    memories.refresh().ignore();
    if (context.mounted) showNotice(context, 'They may show up again');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(hiddenMemoriesProvider).value ?? 0;
    if (count == 0) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.history_toggle_off),
      title: const Text('Memories sent away'),
      subtitle: Text(count == 1 ? 'One' : '$count'),
      trailing: TextButton(
        onPressed: () => _show(context, ref),
        child: const Text('Show again'),
      ),
    );
  }
}
