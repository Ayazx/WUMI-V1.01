import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart';
import 'package:wumi_health/core/theme/app_theme.dart';

void main() {
  for (final value in Brightness.values) {
    test(
      'website ${value.name} uses the production website canvas, typography and control contrast',
      () {
        final dark = value == Brightness.dark;
        final theme = AppTheme.forVariant(
          ThemeVariant.wumiHealth,
          brightness: value,
        );
        final colors = theme.colorScheme;
        expect(
          theme.scaffoldBackgroundColor,
          dark ? const Color(0xff0b0d0e) : const Color(0xfff2fafc),
        );
        expect(colors.surface, dark ? const Color(0xff121517) : Colors.white);
        expect(
          colors.onSurface,
          dark ? const Color(0xfff4f8f5) : const Color(0xff12313a),
        );
        expect(
          colors.error,
          dark ? const Color(0xffff8286) : const Color(0xffa5151d),
        );
        expect(theme.appBarTheme.foregroundColor, colors.onSurface);
        expect(theme.textTheme.headlineLarge!.fontFamily, 'Geist');
        expect(theme.textTheme.bodyMedium!.fontFamily, 'Geist');
        expect(
          theme.textTheme.bodyMedium!.fontFamilyFallback,
          containsAllInOrder(['Inter', 'Noto Sans']),
        );
        for (final button in [
          theme.elevatedButtonTheme.style!,
          theme.filledButtonTheme.style!,
        ]) {
          final on = button.foregroundColor!.resolve({})!;
          final bg = button.backgroundColor!.resolve({})!;
          expect(bg, const Color(0xffc7ff2e));
          expect(on, const Color(0xff0a0c05));
          expect(_contrast(on, bg), greaterThanOrEqualTo(4.5));
          expect(
            _contrast(
              button.foregroundColor!.resolve({WidgetState.disabled})!,
              button.backgroundColor!.resolve({WidgetState.disabled})!,
            ),
            greaterThanOrEqualTo(4.5),
          );
        }
        final form = theme.inputDecorationTheme;
        expect(
          _contrast(form.focusedBorder!.borderSide.color, colors.surface),
          greaterThanOrEqualTo(3),
        );
        expect(
          _contrast(form.enabledBorder!.borderSide.color, colors.surface),
          greaterThanOrEqualTo(3),
        );
        expect(
          _contrast(colors.error, colors.surface),
          greaterThanOrEqualTo(4.5),
        );
      },
    );
  }
  test('saved alternate palettes retain their local type', () {
    for (final variant in [
      ThemeVariant.skyClinical,
      ThemeVariant.tealNavyGold,
      ThemeVariant.cyanPeach,
    ]) {
      final theme = AppTheme.forVariant(variant);
      expect(theme.textTheme.titleLarge!.fontFamily, 'Figtree');
      expect(theme.textTheme.bodyMedium!.fontFamily, 'Noto Sans');
    }
  });
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return x >= y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}
