import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/app.dart';
import 'src/auth/auth_controller.dart';
import 'src/backup/backup_platform.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await initBackgroundBackup();
  } on Object {
    // Background backup is a convenience; the app must still open.
  }

  // Restore the saved session before the first frame, so a signed-in
  // user never sees the sign-in screen flash by.
  final container = ProviderContainer();
  await container.read(authControllerProvider.notifier).restore();

  runApp(
    UncontrolledProviderScope(container: container, child: const NenapuApp()),
  );
}
