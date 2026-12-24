import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';

/// Who is signed in, as far as this device knows.
class Account {
  const Account({required this.name, required this.email});

  /// Empty when none was ever given.
  final String name;
  final String email;

  /// One letter to stand for them, or null when nothing is known.
  String? get initial {
    final from = name.trim().isNotEmpty ? name.trim() : email.trim();
    return from.isEmpty
        ? null
        : String.fromCharCode(from.runes.first).toUpperCase();
  }
}

final accountProvider = Provider<Account>((ref) {
  final record = ref.watch(nenapuClientProvider)?.pb.authStore.record;
  return Account(
    name: record?.getStringValue('name') ?? '',
    email: record?.getStringValue('email') ?? '',
  );
});
