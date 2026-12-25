import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../accounts/copy_text.dart';
import '../auth/auth_controller.dart';
import '../auth/entry_layout.dart';
import '../backup/backup_controller.dart';
import '../router.dart';

/// Whether [address] works only on the machine it was opened on.
bool worksOnlyHere(String address) {
  final host = Uri.tryParse(address)?.host.toLowerCase() ?? '';
  return host == 'localhost' || host == '::1' || host.startsWith('127.');
}

/// What to do once a new server is set up.
class ReadyScreen extends ConsumerStatefulWidget {
  const ReadyScreen({super.key});

  @override
  ConsumerState<ReadyScreen> createState() => _ReadyScreenState();
}

class _ReadyScreenState extends ConsumerState<ReadyScreen> {
  /// Null until Copy is pressed.
  bool? _copied;

  Future<void> _copy(String address) async {
    final copied = await copyText(address);
    if (mounted) setState(() => _copied = copied);
  }

  void _openThen(String page) {
    final router = GoRouter.of(context)..go(Routes.timeline);
    router.push<void>(page).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final address = switch (ref.watch(authControllerProvider)) {
      SignedIn(:final serverUrl) => serverUrl,
      _ => '',
    };
    final onPhone = ref.watch(backupSupportedProvider);

    return EntryLayout(
      pose: NapiPose.saved,
      napiOnPhone: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Your server is ready', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 32),
          if (onPhone)
            _Next(
              icon: Icons.cloud_upload_outlined,
              title: 'Back up this phone',
              children: [
                Text(
                  'Your photos and videos are copied to your server. '
                  'They stay on the phone too.',
                  style: quiet,
                ),
              ],
            )
          else
            _Next(
              icon: Icons.phone_android_outlined,
              title: 'Back up from your phone',
              children: worksOnlyHere(address)
                  ? [
                      Text(
                        'In the Nenapu app, sign in with the address your '
                        'server shows in its terminal. The one in this '
                        'browser works only on this computer.',
                        style: quiet,
                      ),
                    ]
                  : [
                      Text(
                        'In the Nenapu app, sign in with this address:',
                        style: quiet,
                      ),
                      Row(
                        children: [
                          Flexible(
                            child: SelectableText(
                              address,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copy the address',
                            icon: Icon(
                              _copied ?? false
                                  ? Icons.check
                                  : Icons.copy_outlined,
                              size: 20,
                            ),
                            onPressed: () => _copy(address),
                          ),
                        ],
                      ),
                    ],
            ),
          const SizedBox(height: 24),
          _Next(
            icon: Icons.group_outlined,
            title: 'Share the server with family',
            children: [
              Text('Everyone gets their own private photos.', style: quiet),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => context.go(Routes.accounts),
                  child: const Text('Add someone'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
          FilledButton(
            onPressed: onPhone
                ? () => _openThen(Routes.backup)
                : () => context.go(Routes.timeline),
            child: Text(onPhone ? 'Turn on backup' : 'Open Nenapu'),
          ),
          if (onPhone) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => context.go(Routes.timeline),
              child: const Text('Not now'),
            ),
          ],
        ],
      ),
    );
  }
}

class _Next extends StatelessWidget {
  const _Next({
    required this.icon,
    required this.title,
    required this.children,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: theme.colorScheme.primary),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              ...children,
            ],
          ),
        ),
      ],
    );
  }
}
