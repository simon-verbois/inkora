import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/appearance_palette.dart';
import '../../../app/theme/inkora_theme.dart';
import '../domain/ui_preferences.dart';
import 'preference_labels.dart';

/// Follow the system, light or dark, as three swatches.
class AppearancePicker extends StatelessWidget {
  const AppearancePicker({
    super.key,
    required this.preferences,
    required this.onSelect,
  });
  final UiPreferences preferences;
  final ValueChanged<AppAppearance>? onSelect;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final columns = (bounds.maxWidth / (76 * scale)).floor().clamp(1, 3);
      final width = (bounds.maxWidth - 12 * (columns - 1)) / columns;
      return Wrap(
        spacing: 12,
        runSpacing: 6,
        children: [
          for (final appearance in AppAppearance.values)
            SizedBox(
              width: width,
              child: _PaletteTile(
                appearance: appearance,
                selected: preferences.appearance == appearance,
                onTap: onSelect == null ? null : () => onSelect!(appearance),
              ),
            ),
        ],
      );
    },
  );
}

class _PaletteTile extends StatelessWidget {
  const _PaletteTile({
    required this.appearance,
    required this.selected,
    required this.onTap,
  });
  final AppAppearance appearance;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('theme-${appearance.name}'),
          borderRadius: InkRadius.medium,
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The ring of the chosen theme stands off its swatch.
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.all(Radius.circular(17)),
                  border: Border.all(
                    color: selected ? scheme.primary : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.all(Radius.circular(13)),
                      border: Border.all(
                        color: scheme.onSurface.withValues(alpha: .1),
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: const BorderRadius.all(Radius.circular(13)),
                      child: SizedBox(
                        height: 52,
                        child: CustomPaint(
                          painter: _ThemePreview(
                            appearance == AppAppearance.system
                                ? const [
                                    AppAppearance.light,
                                    AppAppearance.dark,
                                  ]
                                : [appearance],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: LText(
                  appearanceLabel(appearance),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: selected ? scheme.primary : scheme.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A flat swatch of the page color with a pill of the accent. "System" shows
/// its light and dark themes on either side of a slant.
class _ThemePreview extends CustomPainter {
  _ThemePreview(this.themes);
  final List<AppAppearance> themes;

  @override
  void paint(Canvas canvas, Size size) {
    final first = AppearancePalette.of(themes.first);
    canvas.drawRect(Offset.zero & size, Paint()..color = first.background);
    if (themes.length > 1) {
      canvas.drawPath(
        Path()
          ..moveTo(size.width * .6, 0)
          ..lineTo(size.width, 0)
          ..lineTo(size.width, size.height)
          ..lineTo(size.width * .4, size.height)
          ..close(),
        Paint()..color = AppearancePalette.of(themes.last).background,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(8, size.height - 16, size.width - 16, 9),
        const Radius.circular(5),
      ),
      Paint()..color = first.accent.withValues(alpha: .5),
    );
  }

  @override
  bool shouldRepaint(_ThemePreview oldDelegate) =>
      !listEquals(oldDelegate.themes, themes);
}
