import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../people/people.dart';
import '../trash/trash.dart';
import 'memories_repository.dart';
import 'memory.dart';

/// The time memories are looked for at. Swapped in tests.
final memoryClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Memories, and the day they are for.
typedef DayMemories = ({DateTime day, List<Memory> items});

/// What the server chose for today. A failure only means that no memories
/// are shown.
final memoriesProvider = AsyncNotifierProvider<Memories, DayMemories>(
  Memories.new,
  retry: (_, _) => null,
);

/// What to show of them: nothing that was deleted since.
final shownMemoriesProvider = Provider<DayMemories?>((ref) {
  final memories = ref.watch(memoriesProvider).value;
  if (memories == null) return null;
  final deleted = ref.watch(deletedPhotosProvider);
  return (
    day: memories.day,
    items: [
      for (final memory in memories.items)
        if (memory.without(deleted) case final left when left.assets.isNotEmpty)
          left,
    ],
  );
});

class Memories extends AsyncNotifier<DayMemories> {
  /// Counts readings, so that the answer to an old one is dropped.
  int _latest = 0;

  @override
  Future<DayMemories> build() async {
    final now = ref.read(memoryClockProvider)();
    if (ref.watch(nenapuClientProvider) == null) {
      return (day: now, items: const <Memory>[]);
    }
    final lifecycle = AppLifecycleListener(
      onResume: () {
        final day = state.value?.day;
        final now = ref.read(memoryClockProvider)();
        if (day == null || dayParameter(day) != dayParameter(now)) {
          refresh().ignore();
        }
      },
    );
    ref
      ..onDispose(lifecycle.dispose)
      // Somebody may have been hidden.
      ..listen(peopleChangesProvider, (_, _) => refresh().ignore());
    return (
      day: now,
      items: await ref.read(memoriesRepositoryProvider).forDay(now),
    );
  }

  /// Asks again, and keeps what was there when that fails.
  Future<void> refresh() async {
    final run = ++_latest;
    final client = ref.read(nenapuClientProvider);
    if (client == null) return;
    final now = ref.read(memoryClockProvider)();
    try {
      final items = await ref.read(memoriesRepositoryProvider).forDay(now);
      if (!ref.mounted ||
          run != _latest ||
          ref.read(nenapuClientProvider) != client) {
        return;
      }
      state = AsyncData((day: now, items: items));
    } on Object {
      return;
    }
  }

  void _show(List<Memory> items) {
    // A reading under way is from before this.
    _latest++;
    state = AsyncData((day: state.requireValue.day, items: items));
  }

  /// Sends a memory away, on screen at once. Returns how to bring it
  /// back, or null, with it back in its place, when that failed.
  Future<Future<bool> Function()?> hide(Memory memory) async {
    final before = state.value?.items;
    if (before == null) return null;
    final repository = ref.read(memoriesRepositoryProvider);
    final client = ref.read(nenapuClientProvider);
    bool same() => ref.mounted && ref.read(nenapuClientProvider) == client;

    void putBack() {
      final now = state.value?.items ?? const <Memory>[];
      if (now.any((m) => m.key == memory.key)) return;
      final left = {for (final m in now) m.key};
      final known = {for (final m in before) m.key};
      _show([
        // In its old place among those that are still here.
        for (final m in before)
          if (m.key == memory.key || left.contains(m.key)) m,
        for (final m in now)
          if (!known.contains(m.key)) m,
      ]);
    }

    _show([
      for (final m in before)
        if (m.key != memory.key) m,
    ]);
    final String id;
    try {
      id = await repository.hide(memory);
    } on Object {
      if (same()) putBack();
      return null;
    }
    // Others may have had photos of these days.
    if (same()) refresh().ignore();
    return () async {
      if (!same()) return true;
      try {
        await repository.show(id);
      } on Object {
        return false;
      }
      if (same()) {
        putBack();
        refresh().ignore();
      }
      return true;
    };
  }
}
