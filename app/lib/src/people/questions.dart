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
  /// Answered here. A list that was asked for before an answer was saved
  /// can arrive after it.
  final _answered = <(String, String?, String?)>{};

  static (String, String?, String?) _key(PersonQuestion question) =>
      (question.person.id, question.face?.id, question.other?.id);

  @override
  Future<List<PersonQuestion>> build() async {
    // New people and corrections change what there is to ask.
    ref.watch(peopleProvider);
    final questions = await ref.watch(peopleRepositoryProvider).questions();
    return [
      for (final question in questions)
        if (!_answered.contains(_key(question))) question,
    ];
  }

  bool _takeBack(PersonQuestion question, List<PersonQuestion> before) {
    _answered.remove(_key(question));
    if (ref.mounted) state = AsyncData(before);
    return false;
  }

  /// Saves an answer. The question goes at once, and comes back when the
  /// answer could not be saved, which returns false.
  Future<bool> answer(PersonQuestion question, {required bool same}) async {
    final before = state.value ?? const [];
    _answered.add(_key(question));
    state = AsyncData([
      for (final other in before)
        if (!identical(other, question)) other,
    ]);
    try {
      await ref.read(peopleRepositoryProvider).answer(question, same: same);
    } on ClientException catch (e) {
      // Somebody in it is gone, so there is nothing left to ask.
      if (e.statusCode != 404) return _takeBack(question, before);
    } on Object {
      return _takeBack(question, before);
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
