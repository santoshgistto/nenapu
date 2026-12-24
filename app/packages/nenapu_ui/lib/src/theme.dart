import 'package:material_ui/material_ui.dart';

import 'colors.dart';
import 'frame.dart';

/// How round things are, from Material 3's scale. What is not named here
/// keeps the corners Material gives it.
abstract final class NenapuCorners {
  static const panel = 28.0;
  static const card = 12.0;
  static const tile = 4.0;
}

/// The app's look, light or dark.
ThemeData nenapuTheme(Brightness brightness) {
  final light = brightness == Brightness.light;
  final colors = light ? lightColors : darkColors;
  final background = light ? lightBackground : darkBackground;
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: background,
    fontFamily: 'DMSans',
    package: 'nenapu_ui',
  );
  final text = base.textTheme;
  TextStyle? heading(TextStyle? style) =>
      style?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.3);

  return base.copyWith(
    textTheme: text.copyWith(
      headlineMedium: heading(text.headlineMedium),
      headlineSmall: heading(text.headlineSmall),
      titleLarge: heading(text.titleLarge),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarThemeData(
      backgroundColor: background,
      foregroundColor: colors.onSurface,
      scrolledUnderElevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: background),
    navigationRailTheme: NavigationRailThemeData(backgroundColor: background),
    navigationDrawerTheme: NavigationDrawerThemeData(
      backgroundColor: background,
      elevation: 0,
      indicatorSize: const Size(NenapuFrame.drawerWidth - 24, 56),
    ),
    // Flat, as in current Material 3.
    searchBarTheme: const SearchBarThemeData(
      elevation: WidgetStatePropertyAll(0),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    inputDecorationTheme: const InputDecorationThemeData(filled: true),
    // Dark text, because white is hard to read on the orange.
    badgeTheme: const BadgeThemeData(backgroundColor: sun, textColor: ink),
  );
}
