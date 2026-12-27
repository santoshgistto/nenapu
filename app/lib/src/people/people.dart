import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../indexing/index_controller.dart';
import 'people_controller.dart';
import 'people_repository.dart';
import 'person.dart';

/// Everybody in the photos, hidden ones included.
final peopleProvider = AsyncNotifierProvider<People, List<Person>>(
  People.new,
  retry: (_, _) => null,
);

class People extends AsyncNotifier<List<Person>> {
  @override
  Future<List<Person>> build() async {
    // Signed out, there is nobody.
    if (ref.watch(nenapuClientProvider) == null) return const [];
    final lifecycle = AppLifecycleListener(onResume: refresh);
    ref
      ..onDispose(lifecycle.dispose)
      // New ones turn up while photos are looked at.
      ..listen(
        faceScanProvider.select((s) => (s.phase, s.indexed ~/ 25)),
        (_, _) => refresh(),
      );
    return ref.read(peopleRepositoryProvider).list();
  }

  /// Reads them again. Returns false, and keeps what was there, when the
  /// server cannot be asked.
  Future<bool> refresh() async {
    try {
      final people = await ref.read(peopleRepositoryProvider).list();
      if (ref.mounted) state = AsyncData(people);
      return true;
    } on Object {
      return false;
    }
  }
}

/// Goes up with every correction, so that pages which show people read
/// them again.
final peopleChangesProvider = NotifierProvider<PeopleChanges, int>(
  PeopleChanges.new,
);

class PeopleChanges extends Notifier<int> {
  @override
  int build() => 0;

  void changed() {
    state++;
    ref.read(peopleProvider.notifier).refresh().ignore();
  }
}

/// Whether to offer People: there is somebody, or this phone is looking.
final peopleOfferedProvider = Provider<bool>((ref) {
  final looking =
      ref.watch(indexSupportedProvider) &&
      ref.watch(peopleEnabledProvider).value == true;
  final people = ref.watch(peopleProvider);
  if (people.hasError) return looking;
  final known = people.value;
  return known != null && (looking || known.isNotEmpty);
});
