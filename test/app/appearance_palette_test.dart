import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/theme/appearance_palette.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:material_ui/material_ui.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final (high, low) = la > lb ? (la, lb) : (lb, la);
  return (high + .05) / (low + .05);
}

void main() {
  test('System previews the Light palette', () {
    final system = AppearancePalette.of(AppAppearance.system);
    final light = AppearancePalette.of(AppAppearance.light);
    expect(system.background, light.background);
    expect(system.accent, light.accent);
  });

  for (final appearance in AppAppearance.values) {
    test('$appearance palette matches its brightness and stays legible', () {
      final palette = AppearancePalette.of(appearance);
      final dark = appearance.isDark;
      final brightness = ThemeData.estimateBrightnessForColor(
        palette.background,
      );
      expect(brightness, dark ? Brightness.dark : Brightness.light);
      // Background, panel and raised surfaces stay distinguishable.
      expect({palette.background, palette.panel, palette.raised}, hasLength(3));
      expect(
        contrast(palette.accent, palette.background),
        greaterThanOrEqualTo(4.5),
        reason: 'accent',
      );
      for (final (role, color) in [
        ('success', palette.success(dark)),
        ('danger', palette.danger(dark)),
      ]) {
        expect(
          contrast(color, palette.background),
          greaterThanOrEqualTo(4.5),
          reason: role,
        );
      }
      // Custom buttons are either fully specified or fully inherited.
      expect(palette.button == null, palette.onButton == null);
      if (palette.button case final button?) {
        expect(
          contrast(palette.onButton!, button),
          greaterThanOrEqualTo(4.5),
          reason: 'button label',
        );
      }
      if (palette.heading case final heading?) {
        expect(
          contrast(heading, palette.background),
          greaterThanOrEqualTo(4.5),
          reason: 'heading',
        );
      }
    });
  }

  test('Inkora is the default dark theme and carries the icon colours', () {
    expect(const UiPreferences().darkTheme, AppAppearance.inkora);
    final theme = InkoraTheme.forAppearance(AppAppearance.inkora);
    final colors = theme.extension<InkoraColors>()!;
    expect(colors.brand, const Color(0xFFE9B774));
    expect(colors.brandGradient, hasLength(3));
    expect(theme.colorScheme.primary, const Color(0xFFE9B774));
    // Light uses the icon's bronzed gold for its logo; other themes keep theirs.
    expect(
      InkoraTheme.forAppearance(AppAppearance.light)
          .extension<InkoraColors>()!
          .brand,
      const Color(0xFF74481C),
    );
    // The other dark themes share the icon's gold foil for the wordmark.
    for (final appearance in [
      AppAppearance.dark,
      AppAppearance.amoled,
      AppAppearance.ocean,
      AppAppearance.forest,
    ]) {
      expect(
        InkoraTheme.forAppearance(appearance)
            .extension<InkoraColors>()!
            .brandGradient,
        hasLength(3),
        reason: appearance.name,
      );
    }
  });

  test('artwork overlays do not depend on the appearance', () {
    final scrimOverWhite = Color.alphaBlend(
      AppearancePalette.scrim,
      Colors.white,
    );
    expect(
      contrast(AppearancePalette.onScrim, scrimOverWhite),
      greaterThan(4.5),
    );
    expect(AppearancePalette.barrier.a, lessThan(1));
  });
}
