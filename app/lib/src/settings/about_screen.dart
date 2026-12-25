import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../auth/auth_controller.dart';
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
        const LicencesTile(),
      ],
    ),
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
