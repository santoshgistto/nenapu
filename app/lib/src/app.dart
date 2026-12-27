import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import 'router.dart';
import 'version/server_version.dart';
import 'version/update_screen.dart';

class NenapuApp extends ConsumerWidget {
  const NenapuApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'Nenapu',
      debugShowCheckedModeBanner: false,
      routerConfig: ref.watch(routerProvider),
      theme: nenapuTheme(Brightness.light),
      darkTheme: nenapuTheme(Brightness.dark),
      builder: (context, child) => Consumer(
        builder: (context, ref, _) {
          final version = ref.watch(serverVersionProvider);
          final misfit = version != null && version.isMisfit;
          return Stack(
            children: [
              // Kept, so that the app is where it was afterwards.
              Offstage(offstage: misfit, child: child),
              if (misfit) UpdateScreen(fitting: version.fitting),
            ],
          );
        },
      ),
    );
  }
}
