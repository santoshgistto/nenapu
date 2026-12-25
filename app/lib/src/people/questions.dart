import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;

import 'people.dart';
import 'people_repository.dart';
import 'person.dart';

/// What the server would like to know, clearest first.
final questionsProvider =
    AsyncNotifierProvider.autoDispose<Questions, List<PersonQuestion>>(
      Questions.new,
      retry: (_, _) => null,
    );

class Questions extends AsyncNotifier<List<PersonQuestion>> {
  @override
  Future<List<PersonQuestion>> build() {
    // New people and corrections change what there is to ask.
    ref.watch(peopleProvider);
    return ref.watch(peopleRepositoryProvider).questions();
  }

  /// Saves an answer. The question goes at once, and comes back when the
  /// answer could not be saved, which returns false.
  Future<bool> answer(PersonQuestion question, {required bool same}) async {
    final before = state.value ?? const [];
    state = AsyncData([
      for (final other in before)
        if (!identical(other, question)) other,
    ]);
    try {
      await ref.read(peopleRepositoryProvider).answer(question, same: same);
    } on ClientException catch (e) {
      // Somebody in it is gone, so there is nothing left to ask.
      if (e.statusCode != 404) {
        if (ref.mounted) state = AsyncData(before);
        return false;
      }
    } on Object {
      if (ref.mounted) state = AsyncData(before);
      return false;
    }
    if (!ref.mounted) return true;
    if (same) {
      ref.read(peopleChangesProvider.notifier).changed();
    } else if (state.value?.isEmpty ?? false) {
      // The server sends some at a time.
      ref.invalidateSelf();
    }
    return true;
  }
}
