import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../auth/auth_controller.dart';
import '../router.dart';
import '../version/server_version.dart';
import '../version/version.dart';
import 'settings_frame.dart';

/// Which server this is, and the licences.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsFrame(
    section: SettingsSection.about,
    body: PageColumn(
      children: [
        if (ref.watch(authControllerProvider) case SignedIn(:final serverUrl))
          ListTile(
            leading: const Icon(Icons.dns_outlined),
            title: const Text('Server address'),
            subtitle: SelectableText(serverUrl),
          ),
        const VersionTile(),
        const ProblemTile(),
        const LicencesTile(),
      ],
    ),
  );
}

/// Which app and which server this is.
class VersionTile extends ConsumerWidget {
  const VersionTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final server = ref.watch(serverVersionProvider)?.version ?? '';
    return ListTile(
      leading: const Icon(Icons.info_outline),
      title: const Text('Version'),
      subtitle: SelectableText(
        ['App $appVersion', if (server.isNotEmpty) 'Server $server'].join('\n'),
      ),
    );
  }
}

class ProblemTile extends StatelessWidget {
  const ProblemTile({super.key});

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.flag_outlined),
    title: const Text('Report a problem'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => context.push(Routes.problem),
  );
}

class LicencesTile extends StatelessWidget {
  const LicencesTile({super.key});

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.description_outlined),
    title: const Text('Licences'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => showLicensePage(context: context, applicationName: 'Nenapu'),
  );
}
