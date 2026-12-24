import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

double contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The table in the design document.
  const table = {
    Brightness.light: (
      background: Color(0xFFF1F7F5),
      panel: Color(0xFFFFFFFF),
      text: Color(0xFF182E2B),
      quiet: Color(0xFF566863),
      fields: Color(0xFFE4EEEA),
      selected: Color(0xFFC8EEE4),
      onSelected: Color(0xFF004E45),
      button: Color(0xFF006C60),
      onButton: Color(0xFFFFFFFF),
    ),
    Brightness.dark: (
      background: Color(0xFF0C1715),
      panel: Color(0xFF13211E),
      text: Color(0xFFE2EEEA),
      quiet: Color(0xFF9DB3AD),
      fields: Color(0xFF1F302C),
      selected: Color(0xFF1F4B43),
      onSelected: Color(0xFFB4F0E1),
      button: Color(0xFF7FD8C4),
      onButton: Color(0xFF00382F),
    ),
  };

  for (final MapEntry(key: brightness, value: wanted) in table.entries) {
    group(brightness.name, () {
      final theme = nenapuTheme(brightness);
      final colors = theme.colorScheme;

      test('uses the colours of the design', () {
        expect(colors.brightness, brightness);
        expect(theme.scaffoldBackgroundColor, wanted.background);
        expect(colors.surface, wanted.panel);
        expect(colors.onSurface, wanted.text);
        expect(colors.onSurfaceVariant, wanted.quiet);
        expect(colors.surfaceContainerHighest, wanted.fields);
        expect(colors.secondaryContainer, wanted.selected);
        expect(colors.onSecondaryContainer, wanted.onSelected);
        expect(colors.primary, wanted.button);
        expect(colors.onPrimary, wanted.onButton);
        expect(theme.badgeTheme.backgroundColor, const Color(0xFFFF5900));
        expect(theme.badgeTheme.textColor, const Color(0xFF001D1C));
      });

      test('text can be read on everything it is put on', () {
        final pairs = {
          'text on background': (
            colors.onSurface,
            theme.scaffoldBackgroundColor,
          ),
          'text on panel': (colors.onSurface, colors.surface),
          'text on fields': (colors.onSurface, colors.surfaceContainerHighest),
          'quiet on background': (
            colors.onSurfaceVariant,
            theme.scaffoldBackgroundColor,
          ),
          'quiet on panel': (colors.onSurfaceVariant, colors.surface),
          'quiet on fields': (
            colors.onSurfaceVariant,
            colors.surfaceContainerHighest,
          ),
          'selected': (colors.onSecondaryContainer, colors.secondaryContainer),
          'button': (colors.onPrimary, colors.primary),
          'link on background': (colors.primary, theme.scaffoldBackgroundColor),
          'link on dialog': (colors.primary, colors.surface),
          'error on background': (colors.error, theme.scaffoldBackgroundColor),
          'problem card': (colors.onErrorContainer, colors.errorContainer),
          'notice': (colors.onInverseSurface, colors.inverseSurface),
          'badge': (
            theme.badgeTheme.textColor!,
            theme.badgeTheme.backgroundColor!,
          ),
        };
        for (final MapEntry(key: name, value: (text, behind))
            in pairs.entries) {
          expect(
            contrast(text, behind),
            greaterThanOrEqualTo(4.5),
            reason: name,
          );
        }
      });

      test('writes in DM Sans', () {
        for (final style in [
          theme.textTheme.headlineSmall,
          theme.textTheme.titleLarge,
          theme.textTheme.bodyMedium,
          theme.textTheme.labelLarge,
        ]) {
          expect(style!.fontFamily, 'packages/nenapu_ui/DMSans');
        }
      });
    });
  }

  test('corners', () {
    expect(NenapuCorners.panel, 28);
    expect(NenapuCorners.card, 12);
    expect(NenapuCorners.tile, 4);
  });

  test('every weight of the font is bundled', () async {
    for (final name in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final font = await rootBundle.load(
        'packages/nenapu_ui/fonts/DMSans-$name.ttf',
      );
      expect(font.lengthInBytes, greaterThan(10000), reason: name);
    }
  });
}
