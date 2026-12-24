import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'grid.small';

/// Whether photos are shown small, with more side by side. Remembered on
/// this device.
final smallTilesProvider = AsyncNotifierProvider<SmallTiles, bool>(
  SmallTiles.new,
);

class SmallTiles extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async =>
      (await SharedPreferences.getInstance()).getBool(_key) ?? false;

  Future<void> toggle() async {
    final small = !(state.value ?? false);
    state = AsyncData(small);
    await (await SharedPreferences.getInstance()).setBool(_key, small);
  }
}

/// Switches between normal and small photos.
class TileSizeButton extends ConsumerWidget {
  const TileSizeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final small = ref.watch(smallTilesProvider).value ?? false;
    return IconButton(
      tooltip: small ? 'Larger photos' : 'Smaller photos',
      icon: Icon(small ? Icons.grid_view : Icons.grid_on),
      onPressed: () => ref.read(smallTilesProvider.notifier).toggle().ignore(),
    );
  }
}
