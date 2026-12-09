import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:material_ui/material_ui.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final (high, low) = la > lb ? (la, lb) : (lb, la);
  return (high + .05) / (low + .05);
}

void main() {
  for (final appearance in AppAppearance.values) {
    test(
      '$appearance: high contrast strengthens text, borders and dividers',
      () {
        final standard = InkoraTheme.forAppearance(appearance);
        final strong = InkoraTheme.forAppearance(
          appearance,
          highContrast: true,
        );
        final surfaces = [
          strong.scaffoldBackgroundColor,
          strong.colorScheme.surface,
          strong.colorScheme.surfaceContainerHighest,
        ];
        for (final surface in surfaces) {
          expect(
            contrast(strong.colorScheme.onSurface, surface),
            greaterThanOrEqualTo(
              contrast(standard.colorScheme.onSurface, surface),
            ),
          );
          expect(
            contrast(strong.colorScheme.onSurface, surface),
            greaterThanOrEqualTo(7),
            reason: 'AAA body text',
          );
          expect(
            contrast(strong.colorScheme.onSurfaceVariant, surface),
            greaterThanOrEqualTo(7),
            reason: 'secondary text',
          );
          expect(
            contrast(strong.colorScheme.outline, surface),
            greaterThanOrEqualTo(3),
            reason: 'non-text contrast of borders',
          );
          expect(
            contrast(strong.colorScheme.outline, surface),
            greaterThan(contrast(standard.colorScheme.outline, surface)),
          );
        }
        expect(strong.dividerTheme.color!.a, 1);
        expect(standard.dividerTheme.color!.a, lessThan(1));
        expect(
          strong.extension<InkoraColors>()!.border,
          strong.colorScheme.outline,
        );
      },
    );

    test('$appearance: both options are off by default and change nothing', () {
      final standard = InkoraTheme.forAppearance(appearance);
      final explicit = InkoraTheme.forAppearance(
        appearance,
        highContrast: false,
        largeTouchTargets: false,
      );
      expect(explicit.colorScheme, standard.colorScheme);
      expect(explicit.dividerTheme.color, standard.dividerTheme.color);
      expect(standard.listTileTheme.minTileHeight, isNull);
      expect(
        standard.extension<InkoraAccessibility>()!.largeTouchTargets,
        isFalse,
      );
    });
  }

  test('large touch targets raise every control minimum to 56 dp', () {
    final theme = InkoraTheme.forAppearance(
      AppAppearance.light,
      largeTouchTargets: true,
    );
    expect(theme.listTileTheme.minTileHeight, 56);
    for (final style in [
      theme.filledButtonTheme.style,
      theme.outlinedButtonTheme.style,
      theme.textButtonTheme.style,
      theme.iconButtonTheme.style,
    ]) {
      final size = style!.minimumSize!.resolve({})!;
      expect(size.height, 56);
      expect(size.width, greaterThanOrEqualTo(56));
    }
    final standard = InkoraTheme.forAppearance(AppAppearance.light);
    expect(
      standard.filledButtonTheme.style!.minimumSize!.resolve({})!.height,
      InkoraLayout.controlHeight,
    );
  });

  testWidgets('InkoraLayout.touchTargetOf follows the theme', (tester) async {
    late double standard, large;
    Widget probe(ThemeData theme, void Function(double) out) => MaterialApp(
      theme: theme,
      themeAnimationDuration: Duration.zero,
      home: Builder(
        builder: (context) {
          out(InkoraLayout.touchTargetOf(context));
          return const SizedBox();
        },
      ),
    );
    await tester.pumpWidget(
      probe(
        InkoraTheme.forAppearance(AppAppearance.light),
        (v) => standard = v,
      ),
    );
    await tester.pumpWidget(
      probe(
        InkoraTheme.forAppearance(AppAppearance.light, largeTouchTargets: true),
        (v) => large = v,
      ),
    );
    expect(standard, 48);
    expect(large, 56);
    // A theme without the extension (plain Material) keeps 48 dp.
    late double plain;
    await tester.pumpWidget(probe(ThemeData(), (v) => plain = v));
    expect(plain, 48);
  });
}
