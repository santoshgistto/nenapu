import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../library/asset.dart';
import '../library/selection.dart';
import 'trash.dart';

const deleteFailed = "Couldn't delete. Try again.";

/// Puts [assets] in the trash and offers to bring them back. Returns
/// whether any went. Only for servers with a trash.
Future<bool> moveToTrash(
  BuildContext context,
  WidgetRef ref,
  List<Asset> assets,
) async {
  // Outlasts the page this was asked from, which often goes away.
  final screen = Navigator.of(context).context;
  final moved = await ref.read(trashProvider.notifier).move(assets);
  if (moved == null) {
    if (screen.mounted) showNotice(screen, deleteFailed);
    return false;
  }

  Future<void> undo() async {
    final done = await moved.undo();
    if (!screen.mounted || done == null) return;
    if (done) {
      showNotice(screen, 'Restored');
    } else {
      showNotice(
        screen,
        "Couldn't restore everything.",
        action: (label: 'Try again', onPressed: undo),
      );
    }
  }

  if (screen.mounted) {
    showNotice(
      screen,
      moved.count < assets.length
          ? '${moved.count} moved to trash. The others were not deleted.'
          : moved.count == 1
          ? 'Moved to trash'
          : '${moved.count} moved to trash',
      action: (label: 'Undo', onPressed: undo),
    );
  }
  return true;
}

/// Puts the ticked photos in the trash. Nothing on a server without one,
/// where a slip would lose many photos at once.
class DeleteButton extends ConsumerStatefulWidget {
  const DeleteButton({
    super.key,
    required this.selection,
    required this.assets,
  });

  final Selection selection;
  final List<Asset> assets;

  @override
  ConsumerState<DeleteButton> createState() => _DeleteButtonState();
}

class _DeleteButtonState extends ConsumerState<DeleteButton> {
  bool _busy = false;

  Future<void> _delete() async {
    final chosen = [
      for (final asset in widget.assets)
        if (widget.selection.contains(asset.id)) asset,
    ];
    setState(() => _busy = true);
    // What was deleted leaves the selection with the grid.
    await moveToTrash(context, ref, chosen);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ref.watch(trashOfferedProvider)
      ? IconButton(
          tooltip: 'Delete',
          icon: const Icon(Icons.delete_outline),
          onPressed: _busy ? null : _delete,
        )
      : const SizedBox.shrink();
}
