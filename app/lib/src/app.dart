import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import 'router.dart';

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
    );
  }
}
