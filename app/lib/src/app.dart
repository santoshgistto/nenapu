import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'router.dart';

// The logo's colours.
const _arch = Color(0xFF003F3D);
const _hill = Color(0xFF008675);
const _sun = Color(0xFFFF5900);
const _ink = Color(0xFF001D1C);

class NenapuApp extends ConsumerWidget {
  const NenapuApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'Nenapu',
      debugShowCheckedModeBanner: false,
      routerConfig: ref.watch(routerProvider),
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
    );
  }
}

ThemeData _theme(Brightness brightness) {
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: _hill,
      brightness: brightness,
      // The dark green is too dark to use on a dark background, so dark
      // mode keeps the light teal made from the seed.
      primary: brightness == Brightness.light ? _arch : null,
    ),
    // Dark text, because white is hard to read on the orange.
    badgeTheme: const BadgeThemeData(backgroundColor: _sun, textColor: _ink),
  );
}
