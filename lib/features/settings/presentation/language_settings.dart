import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_dropdown.dart';
import '../../../app/widgets/ink_settings_section.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../application/ui_preferences_provider.dart';

/// The application language row. [detailed] adds the explanation shown on the
/// language page and in guided setup, where the row stands alone.
class LanguageSettings extends ConsumerWidget {
  const LanguageSettings({
    super.key,
    this.showTitle = true,
    this.detailed = true,
  });
  final bool showTitle;
  final bool detailed;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(uiPreferencesProvider).asData?.value;
    if (preferences == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTitle) const InkSettingsHeading(title: 'Language', first: true),
        if (detailed) ...[
          const LText(
            'Use your device language, or choose an application language. Book titles and server metadata stay unchanged.',
          ),
          const SizedBox(height: InkSpace.lg),
        ],
        InkChoiceTile<String>(
          key: const Key('app-language'),
          icon: InkIcons.globe,
          title: context.tr('App language'),
          value: languageNames.containsKey(preferences.locale)
              ? preferences.locale
              : 'system',
          items: [
            const InkDropdownOption(
              value: 'system',
              child: LText('System default'),
            ),
            for (final language in languageNames.entries)
              InkDropdownOption(
                value: language.key,
                child: Text(language.value),
              ),
          ],
          onChanged: (value) async {
            try {
              await (await ref.read(uiPreferencesStoreProvider)).update(
                (current) => current.copyWith(
                  locale: value == 'system' ? null : value,
                  systemLocale: value == 'system',
                ),
              );
            } catch (_) {
              if (context.mounted) {
                notifyInk(context, 'Unable to save language.');
              }
            }
          },
        ),
      ],
    );
  }
}
