import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';

/// Who is signed in, as far as this device knows.
class Account {
  const Account({required this.name, required this.email, this.admin = false});

  /// Empty when none was ever given.
  final String name;
  final String email;

  /// Whether they manage the server's accounts.
  final bool admin;

  /// One letter to stand for them, or null when nothing is known.
  String? get initial {
    final from = name.trim().isNotEmpty ? name.trim() : email.trim();
    return from.isEmpty
        ? null
        : String.fromCharCode(from.runes.first).toUpperCase();
  }
}

final accountProvider = Provider<Account>((ref) {
  final store = ref.watch(nenapuClientProvider)?.pb.authStore;
  // The account can change while signed in.
  final changes = store?.onChange.listen((_) => ref.invalidateSelf());
  ref.onDispose(() => changes?.cancel().ignore());
  final record = store?.record;
  return Account(
    name: record?.getStringValue('name') ?? '',
    email: record?.getStringValue('email') ?? '',
    admin: record?.getBoolValue('admin') ?? false,
  );
});
