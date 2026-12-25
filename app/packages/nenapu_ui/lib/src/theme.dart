import 'package:material_ui/material_ui.dart';

import 'colors.dart';

/// How round things are. Buttons are fully round.
abstract final class NenapuCorners {
  static const panel = 26.0;
  static const card = 18.0;
  static const field = 14.0;
  static const tile = 5.0;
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

  // Underlined rather than outlined, so that the label sits inside.
  InputBorder field(BorderSide side) => UnderlineInputBorder(
    borderRadius: BorderRadius.circular(NenapuCorners.field),
    borderSide: side,
  );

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
    dialogTheme: DialogThemeData(backgroundColor: colors.surface),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerHighest),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NenapuCorners.field),
          ),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(vertical: 8),
        ),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NenapuCorners.field),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surface,
      modalBackgroundColor: colors.surface,
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      shape: StadiumBorder(),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NenapuCorners.field),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: colors.surfaceContainerHighest,
      border: field(BorderSide.none),
      enabledBorder: field(BorderSide.none),
      focusedBorder: field(BorderSide(color: colors.primary, width: 2)),
      errorBorder: field(BorderSide(color: colors.error)),
      focusedErrorBorder: field(BorderSide(color: colors.error, width: 2)),
    ),
    // Dark text, because white is hard to read on the orange.
    badgeTheme: const BadgeThemeData(backgroundColor: sun, textColor: ink),
  );
}
