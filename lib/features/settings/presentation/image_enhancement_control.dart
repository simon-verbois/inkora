import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_dropdown.dart';
import '../../../app/widgets/ink_settings_section.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../core/images/image_enhancement.dart';
import '../application/ui_preferences_provider.dart';

class ImageEnhancementControl extends ConsumerStatefulWidget {
  const ImageEnhancementControl({super.key});
  @override
  ConsumerState<ImageEnhancementControl> createState() =>
      _ImageEnhancementControlState();
}

class _ImageEnhancementControlState
    extends ConsumerState<ImageEnhancementControl> {
  bool _saving = false;
  Future<void> _save(ImageEnhancement value) async {
    setState(() => _saving = true);
    try {
      await (await ref.read(uiPreferencesStoreProvider))
          .update((current) => current.copyWith(imageEnhancement: value));
    } catch (_) {
      if (mounted) {
        notifyInk(context, 'Unable to save appearance settings. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(
      uiPreferencesProvider.select(
        (state) =>
            state.asData?.value.imageEnhancement ?? ImageEnhancement.balanced,
      ),
    );
    return InkSettingsSection(
      title: 'Upscaling and sharpening',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LText(
            'Device setting: applies to every book and cover on this device. Sharpens enlarged images; missing detail cannot be reconstructed.',
          ),
          const SizedBox(height: InkSpace.lg),
          InkDropdown<ImageEnhancement>(
            value: value,
            decoration: InputDecoration(labelText: context.tr('Strength')),
            items: [
              for (final level in ImageEnhancement.values)
                InkDropdownOption(
                  value: level,
                  child: LText(switch (level) {
                    ImageEnhancement.off => 'Off',
                    ImageEnhancement.gentle => 'Gentle',
                    ImageEnhancement.balanced => 'Balanced',
                    ImageEnhancement.strong => 'Strong',
                  }),
                ),
            ],
            onChanged: _saving ? null : _save,
          ),
        ],
      ),
    );
  }
}
