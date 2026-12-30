import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_settings_card.dart';
import '../../../app/widgets/ink_slider.dart';
import '../application/ui_preferences_provider.dart';
import '../domain/ui_preferences.dart';
import 'settings_preference_saving.dart';

/// Interface text size, reduced motion, stronger contrast and larger touch
/// targets: one flat block of rows, shared by the main Settings page, the
/// Accessibility page and guided setup. Each control is one preference write.
class AccessibilitySettings extends ConsumerStatefulWidget {
  const AccessibilitySettings({super.key});
  @override
  ConsumerState<AccessibilitySettings> createState() =>
      _AccessibilitySettingsState();
}

class _AccessibilitySettingsState extends ConsumerState<AccessibilitySettings>
    with SettingsPreferenceSaving<AccessibilitySettings> {
  @override
  String get saveFailureMessage => 'Unable to save accessibility settings.';

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(uiPreferencesProvider);
    final preferences = data.asData?.value ?? const UiPreferences();
    final locked = savingPreferences || !data.hasValue;
    return InkSettingsCard(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: InkSpace.sm),
            InkSlider(
              sliderKey: const Key('interface-text-scale'),
              label: context.tr('Interface text size'),
              value: preferences.textScale,
              min: UiPreferences.minTextScale,
              max: UiPreferences.maxTextScale,
              divisions: 9,
              enabled: !savingPreferences,
              formatValue: (value) =>
                  context.tr('{0} %', [(value * 100).round()]),
              onCommitted: (value) => savePreferences(
                (current) => current.copyWith(textScale: value),
              ),
            ),
            LText(
              'Applied in addition to your device text size.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: InkSpace.sm),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const InkSettingsIcon(InkIcons.pause),
          title: const LText('Reduce motion'),
          subtitle: const LText(
            'Disable theme, navigation and page turn animations.',
          ),
          value: preferences.reduceMotion,
          onChanged: locked
              ? null
              : (value) => savePreferences(
                  (current) => current.copyWith(reduceMotion: value),
                ),
        ),
        SwitchListTile(
          key: const Key('accessibility-high-contrast'),
          contentPadding: EdgeInsets.zero,
          secondary: const InkSettingsIcon(InkIcons.circleHalf),
          title: const LText('High contrast'),
          subtitle: const LText(
            'Stronger text, borders and dividers in every theme.',
          ),
          value: preferences.highContrast,
          onChanged: locked
              ? null
              : (value) => savePreferences(
                  (current) => current.copyWith(highContrast: value),
                ),
        ),
        SwitchListTile(
          key: const Key('accessibility-large-touch-targets'),
          contentPadding: EdgeInsets.zero,
          secondary: const InkSettingsIcon(InkIcons.hand),
          title: const LText('Larger touch targets'),
          subtitle: const LText(
            'Make buttons and list rows bigger and easier to tap.',
          ),
          value: preferences.largeTouchTargets,
          onChanged: locked
              ? null
              : (value) => savePreferences(
                  (current) => current.copyWith(largeTouchTargets: value),
                ),
        ),
      ],
    );
  }
}
