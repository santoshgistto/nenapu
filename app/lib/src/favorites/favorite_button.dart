import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../library/asset.dart';
import '../library/selection.dart';
import 'favorite_marks.dart';

const favoriteFailed = "Couldn't change your favorites. Try again.";

/// Marks the ticked photos as favorites, or unmarks them when they all
/// already are. Nothing on a server without favorites.
class FavoriteButton extends ConsumerStatefulWidget {
  const FavoriteButton({
    super.key,
    required this.selection,
    required this.assets,
  });

  final Selection selection;
  final List<Asset> assets;

  @override
  ConsumerState<FavoriteButton> createState() => _FavoriteButtonState();
}

class _FavoriteButtonState extends ConsumerState<FavoriteButton> {
  bool _saving = false;

  Future<void> _mark(List<Asset> chosen, bool favorite) async {
    setState(() => _saving = true);
    // This button goes away with the selection, before the notice.
    final screen = Navigator.of(context).context;
    final marks = ref.read(favoriteMarksProvider.notifier);
    var changed = 0;
    for (final asset in chosen) {
      if (!await marks.mark(asset, favorite)) {
        if (mounted) setState(() => _saving = false);
        if (screen.mounted) showNotice(screen, favoriteFailed);
        return;
      }
      changed++;
    }
    if (!mounted || !screen.mounted) return;
    widget.selection.clear();
    showNotice(
      screen,
      favorite
          ? 'Added $changed to Favorites'
          : 'Removed $changed from Favorites',
    );
  }

  @override
  Widget build(BuildContext context) {
    final marks = ref.watch(favoriteMarksProvider);
    final chosen = [
      for (final asset in widget.assets)
        if (widget.selection.contains(asset.id)) asset,
    ];
    if (chosen.isEmpty || chosen.any((asset) => marks.of(asset) == null)) {
      return const SizedBox.shrink();
    }
    // Saving changes the marks one by one; the button stays as it was.
    final all = !_saving && chosen.every((asset) => marks.of(asset)!);
    return IconButton(
      tooltip: all ? 'Remove from favorites' : 'Add to favorites',
      icon: Icon(all ? Icons.favorite : Icons.favorite_border),
      onPressed: _saving
          ? null
          : () => _mark([
              for (final asset in chosen)
                if (marks.of(asset) == all) asset,
            ], !all),
    );
  }
}
