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
  Future<void> _save({
    ImageEnhancement? level,
    ImageEnhancementMethod? method,
  }) async {
    setState(() => _saving = true);
    try {
      await (await ref.read(uiPreferencesStoreProvider)).update(
        (current) => current.copyWith(
          imageEnhancement: level,
          imageEnhancementMethod: method,
        ),
      );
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
    final method = ref.watch(
      uiPreferencesProvider.select(
        (state) =>
            state.asData?.value.imageEnhancementMethod ??
            ImageEnhancementMethod.standard,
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
            onChanged: _saving ? null : (level) => _save(level: level),
          ),
          const SizedBox(height: InkSpace.lg),
          InkDropdown<ImageEnhancementMethod>(
            value: method,
            decoration: InputDecoration(labelText: context.tr('Method')),
            items: const [
              InkDropdownOption(
                value: ImageEnhancementMethod.standard,
                child: LText('Standard'),
              ),
              InkDropdownOption(
                value: ImageEnhancementMethod.edgeAdaptive,
                child: LText('Edge-adaptive (experimental)'),
              ),
            ],
            onChanged: _saving || value == ImageEnhancement.off
                ? null
                : (method) => _save(method: method),
          ),
          const SizedBox(height: InkSpace.sm),
          const LText(
            'Edge-adaptive steepens real edges and may look artificial on some artwork. It applies to pages and covers, not to PDF or EPUB.',
          ),
        ],
      ),
    );
  }
}
