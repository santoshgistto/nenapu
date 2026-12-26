import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../api/nenapu_client.dart';
import '../library/asset_picture.dart';
import '../library/asset_tile.dart' show AssetSource;
import '../router.dart';
import 'memories.dart';
import 'memory.dart';

/// Today's memories side by side, above the timeline.
class MemoryRow extends ConsumerWidget {
  const MemoryRow({super.key, required this.client, required this.memories});

  final NenapuClient client;
  final DayMemories memories;

  static const _below = 12.0;

  /// How much room it takes, known before it is drawn.
  static double heightOf(BuildContext context) =>
      MemoryCard.sizeOf(context).height + _below;

  void _open(BuildContext context, Memory memory) => context.push(
    Routes.asset(memory.assets.first.id),
    extra: AssetSource(name: 'memory ${memory.key}', assets: memory.assets),
  );

  Future<void> _hide(BuildContext context, WidgetRef ref, Memory memory) async {
    // Outlasts this row, which goes away with its last card.
    final screen = Navigator.of(context).context;
    final undo = await ref.read(memoriesProvider.notifier).hide(memory);
    if (!screen.mounted) return;
    if (undo == null) {
      showNotice(screen, "Couldn't save that. Try again.");
      return;
    }

    Future<void> bringBack() async {
      if (await undo() || !screen.mounted) return;
      showNotice(
        screen,
        "Couldn't bring it back.",
        action: (label: 'Try again', onPressed: bringBack),
      );
    }

    showNotice(
      screen,
      switch (memory.person) {
        final person? => "You won't see memories of ${person.name} again",
        null => "You won't see this memory again",
      },
      action: (label: 'Undo', onPressed: bringBack),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => SizedBox(
    height: heightOf(context),
    child: Padding(
      padding: const EdgeInsets.only(bottom: _below),
      child: ScrollConfiguration(
        // A mouse can pull the row too; it has no other way to move it.
        behavior: ScrollConfiguration.of(context).copyWith(
          dragDevices: PointerDeviceKind.values.toSet(),
          scrollbars: false,
        ),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: photoMargin),
          itemCount: memories.items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (context, index) {
            final memory = memories.items[index];
            return MemoryCard(
              key: ValueKey('memory ${memory.key}'),
              picture: AssetPicture(
                client: client,
                asset: memory.cover,
                // The square one would be blurred at this size.
                size: AssetImageSize.preview,
              ),
              // Broken there rather than within "3 years ago".
              title: memory.person == null
                  ? memoryTitle(memory, memories.day).replaceFirst(', ', ',\n')
                  : memoryTitle(memory, memories.day),
              detail: memoryDates(memory),
              label: memoryLabel(memory, memories.day),
              onTap: () => _open(context, memory),
              onHide: () => _hide(context, ref, memory),
            );
          },
        ),
      ),
    ),
  );
}
