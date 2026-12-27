import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';

/// Which version the signed-in server is. Null when signed out, and until
/// the server has answered.
final serverVersionProvider =
    NotifierProvider<ServerVersionController, ServerVersion?>(
      ServerVersionController.new,
    );

/// Whether the server and this app are known not to fit together. Nothing
/// is sent or read then until one of them has been updated.
final misfitProvider = Provider<bool>(
  (ref) => ref.watch(serverVersionProvider)?.isMisfit ?? false,
);

class ServerVersionController extends Notifier<ServerVersion?> {
  @override
  ServerVersion? build() {
    if (ref.watch(nenapuClientProvider) == null) return null;
    // Either may have been updated while the app was away.
    final lifecycle = AppLifecycleListener(onResume: check);
    ref.onDispose(lifecycle.dispose);
    Future.microtask(check);
    return null;
  }

  /// Asks the server. Without an answer everything stays as it was.
  Future<void> check() async {
    final client = ref.read(nenapuClientProvider);
    if (client == null) return;
    try {
      final version = await client.serverVersion();
      if (ref.mounted && ref.read(nenapuClientProvider) == client) {
        state = version;
      }
    } on Object {
      return;
    }
  }
}
