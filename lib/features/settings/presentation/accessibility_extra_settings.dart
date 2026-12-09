import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/widgets/ink_settings_section.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../application/ui_preferences_provider.dart';

/// Extra Accessibility controls appended after the reading-comfort section:
/// stronger contrast and larger touch targets. Both are off by default and
/// apply through the application theme.
class AccessibilityExtraSettings extends ConsumerWidget {
  const AccessibilityExtraSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(
      uiPreferencesProvider.select(
        (value) => value.asData?.value == null
            ? null
            : (
                value.asData!.value.highContrast,
                value.asData!.value.largeTouchTargets,
              ),
      ),
    );
    if (preferences == null) return const SizedBox.shrink();
    final (highContrast, largeTouchTargets) = preferences;
    Future<void> save(bool? contrast, bool? touch) async {
      try {
        await (await ref.read(uiPreferencesStoreProvider)).update(
          (current) => current.copyWith(
            highContrast: contrast,
            largeTouchTargets: touch,
          ),
        );
      } catch (_) {
        if (context.mounted) {
          notifyInk(context, 'Unable to save accessibility settings.');
        }
      }
    }

    return InkSettingsSection(
      title: 'Contrast and touch targets',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            key: const Key('accessibility-high-contrast'),
            contentPadding: EdgeInsets.zero,
            title: const LText('High contrast'),
            subtitle: const LText(
              'Stronger text, borders and dividers in every theme.',
            ),
            value: highContrast,
            onChanged: (value) => save(value, null),
          ),
          SwitchListTile(
            key: const Key('accessibility-large-touch-targets'),
            contentPadding: EdgeInsets.zero,
            title: const LText('Larger touch targets'),
            subtitle: const LText(
              'Make buttons and list rows bigger and easier to tap.',
            ),
            value: largeTouchTargets,
            onChanged: (value) => save(null, value),
          ),
        ],
      ),
    );
  }
}
