import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/app.dart';
import 'src/auth/auth_controller.dart';
import 'src/backup/backup_platform.dart';
import 'src/library/tile_size.dart';
import 'src/settings/model_licences.dart';
import 'src/problem/problem_log.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  watchForProblems();
  addModelLicences();
  try {
    await initBackgroundBackup();
  } on Object {
    // Background backup is a convenience; the app must still open.
  }

  // Restore the saved session before the first frame, so a signed-in
  // user never sees the sign-in screen flash by.
  final container = ProviderContainer();
  await container.read(authControllerProvider.notifier).restore();

  // So the photos do not change size right after the first frame.
  try {
    await container.read(smallTilesProvider.future);
  } on Object {
    // Normal size will do.
  }

  runApp(
    UncontrolledProviderScope(container: container, child: const NenapuApp()),
  );

  // Sessions end after a week unless they are renewed.
  container.read(authControllerProvider.notifier).refresh().ignore();
}
