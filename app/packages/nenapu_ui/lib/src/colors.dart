import 'package:material_ui/material_ui.dart';

/// Behind everything.
const lightBackground = Color(0xFFF1F7F5);
const darkBackground = Color(0xFF0C1715);

/// The logo's orange and its near-black, for counts of things waiting.
const sun = Color(0xFFFF5900);
const ink = Color(0xFF001D1C);

/// The logo's green, from which the colours not named below are made.
const _hill = Color(0xFF008675);

final lightColors = ColorScheme.fromSeed(seedColor: _hill).copyWith(
  primary: const Color(0xFF006C60),
  onPrimary: const Color(0xFFFFFFFF),
  primaryContainer: const Color(0xFFC8EEE4),
  onPrimaryContainer: const Color(0xFF004E45),
  secondaryContainer: const Color(0xFFC8EEE4),
  onSecondaryContainer: const Color(0xFF004E45),
  surface: const Color(0xFFFFFFFF),
  onSurface: const Color(0xFF182E2B),
  onSurfaceVariant: const Color(0xFF566863),
  surfaceContainerLowest: const Color(0xFFFFFFFF),
  surfaceContainerLow: lightBackground,
  surfaceContainer: const Color(0xFFEDF4F2),
  surfaceContainerHigh: const Color(0xFFE8F1EE),
  surfaceContainerHighest: const Color(0xFFE4EEEA),
  outlineVariant: const Color(0xFFDAE5E1),
  error: const Color(0xFFA5300A),
  onError: const Color(0xFFFFFFFF),
  errorContainer: const Color(0xFFFDECE6),
  onErrorContainer: const Color(0xFF7A2206),
  inverseSurface: const Color(0xFF182E2B),
  onInverseSurface: const Color(0xFFF1F7F5),
);

final darkColors =
    ColorScheme.fromSeed(
      seedColor: _hill,
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF7FD8C4),
      onPrimary: const Color(0xFF00382F),
      primaryContainer: const Color(0xFF1F4B43),
      onPrimaryContainer: const Color(0xFFB4F0E1),
      secondaryContainer: const Color(0xFF1F4B43),
      onSecondaryContainer: const Color(0xFFB4F0E1),
      surface: const Color(0xFF13211E),
      onSurface: const Color(0xFFE2EEEA),
      onSurfaceVariant: const Color(0xFF9DB3AD),
      surfaceContainerLowest: darkBackground,
      surfaceContainerLow: const Color(0xFF162522),
      surfaceContainer: const Color(0xFF192926),
      surfaceContainerHigh: const Color(0xFF1C2D29),
      surfaceContainerHighest: const Color(0xFF1F302C),
      outlineVariant: const Color(0xFF263B36),
      error: const Color(0xFFFFB59D),
      onError: const Color(0xFF5A1B05),
      errorContainer: const Color(0xFF4A1D0F),
      onErrorContainer: const Color(0xFFFFDBD0),
      inverseSurface: const Color(0xFFE2EEEA),
      onInverseSurface: const Color(0xFF182E2B),
    );
