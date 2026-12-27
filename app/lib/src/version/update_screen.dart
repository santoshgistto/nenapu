import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../auth/auth_controller.dart';
import 'server_version.dart';
import 'version.dart';

/// Covers the app while it and the server do not fit together.
class UpdateScreen extends ConsumerWidget {
  const UpdateScreen({super.key, required this.fitting});

  final Fitting fitting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (title, body) = switch (fitting) {
      Fitting.appIsOld when kIsWeb => (
        'Your server has been updated',
        'Reload this page to go on.',
      ),
      Fitting.appIsOld => (
        'Update the Nenapu app',
        'Your server is newer than this app. Install the same version on '
            'this phone. Your photos are safe, and backup goes on after '
            'that.',
      ),
      _ => (
        'Update your Nenapu server',
        'This app is newer than your server. Install the same version '
            'there, or ask whoever looks after it. Your photos are safe, '
            'and backup goes on after that.',
      ),
    };
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Message(
                icon: Icons.system_update_outlined,
                title: title,
                body: '$body\n\nThis app: $appVersion',
                action: FilledButton(
                  onPressed: () =>
                      ref.read(serverVersionProvider.notifier).check(),
                  child: const Text('Check again'),
                ),
                secondary: TextButton(
                  onPressed: () =>
                      ref.read(authControllerProvider.notifier).signOut(),
                  child: const Text('Sign out'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
