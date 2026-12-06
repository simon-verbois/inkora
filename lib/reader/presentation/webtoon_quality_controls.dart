import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_strings.dart';
import '../domain/reading_settings.dart';
import '../domain/webtoon_layout.dart';
import 'reader_settings_layout.dart';

/// Webtoon quality preset, custom sliders and the resolved on-screen budget.
class WebtoonQualityControls extends StatelessWidget {
  const WebtoonQualityControls({
    required this.settings,
    required this.maximumStripRatio,
    required this.onChanged,
    super.key,
  });
  final ReadingSettings settings;

  /// Tallest strip height/width ratio of the book (infinite when unknown).
  final double maximumStripRatio;

  /// Persists one override; null while the editor is loading.
  final void Function(String key, Object? value)? onChanged;

  @override
  Widget build(BuildContext context) {
    final quality = settings.webtoonQuality;
    final custom = settings.customWebtoon;
    final profile = settings.webtoonProfile;
    final size = MediaQuery.sizeOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final width = WebtoonLayout.readingWidth(
      size.width,
      size.height,
      fullWidth: settings.fit == ReadingFit.width,
    );
    final budget = WebtoonBudget.resolve(
      profile,
      physicalWidth: width * ratio,
      physicalHeight: size.height * ratio,
      maximumStripScreens: width * maximumStripRatio / size.height,
    );
    final theme = Theme.of(context);
    Widget slider({
      required String key,
      required String label,
      required String value,
      required double current,
      required double min,
      required double max,
      required int divisions,
      required ValueChanged<double> onChanged,
    }) => InkSlider(
      sliderKey: Key('webtoon-$key'),
      label: label,
      value: current.clamp(min, max),
      min: min,
      max: max,
      divisions: divisions,
      enabled: this.onChanged != null,
      formatValue: (v) => switch (key) {
        'sharpness' => context.tr('{0} %', [(v * 100).round()]),
        'preload' => AppStrings.of(context).quantity(v.round(), 'screen'),
        _ => context.tr('{0} MiB', [v.round()]),
      },
      onCommitted: onChanged,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        ReaderChoiceGroup(
          id: 'webtoon-quality',
          label: 'Webtoon image quality',
          choices: const {
            'saver': 'Saver',
            'balanced': 'Balanced',
            'sharp': 'Sharp',
            'custom': 'Custom',
          },
          selected: quality.name,
          onSelected: onChanged == null
              ? null
              : (value) => onChanged!('webtoonQuality', value),
        ),
        const SizedBox(height: 6),
        LText(switch (quality) {
          WebtoonQuality.saver =>
            'Lightest on memory and data · softer images, less preloading.',
          WebtoonQuality.balanced =>
            'Recommended · sharp strips with smooth scrolling.',
          WebtoonQuality.sharp => 'Full screen resolution · uses more memory.',
          WebtoonQuality.custom => 'Adjust each control to your device.',
        }, style: theme.textTheme.bodySmall),
        if (quality == WebtoonQuality.custom) ...[
          const SizedBox(height: 8),
          slider(
            key: 'sharpness',
            label: context.tr("Sharpness"),
            value: context.tr('{0} %', [(custom.sharpness * 100).round()]),
            current: custom.sharpness,
            min: WebtoonQualityProfile.minSharpness,
            max: WebtoonQualityProfile.maxSharpness,
            divisions: 10,
            onChanged: (v) =>
                onChanged?.call('webtoonSharpness', (v * 20).round() / 20),
          ),
          slider(
            key: 'preload',
            label: context.tr("Preload ahead"),
            value: AppStrings.of(context)
                .quantity(custom.preloadScreens, 'screen'),
            current: custom.preloadScreens.toDouble(),
            min: WebtoonQualityProfile.minPreload.toDouble(),
            max: WebtoonQualityProfile.maxPreload.toDouble(),
            divisions:
                WebtoonQualityProfile.maxPreload -
                WebtoonQualityProfile.minPreload,
            onChanged: (v) => onChanged?.call('webtoonPreload', v.round()),
          ),
          slider(
            key: 'memory',
            label: context.tr("Image memory"),
            value: context.tr('{0} MiB', [custom.memoryMiB]),
            current: custom.memoryMiB.toDouble(),
            min: WebtoonQualityProfile.minMemoryMiB.toDouble(),
            max: WebtoonQualityProfile.maxMemoryMiB.toDouble(),
            divisions:
                (WebtoonQualityProfile.maxMemoryMiB -
                    WebtoonQualityProfile.minMemoryMiB) ~/
                16,
            onChanged: (v) =>
                onChanged?.call('webtoonMemoryMiB', (v / 16).round() * 16),
          ),
        ],
        LText(
          budget.preloadScreens < profile.preloadScreens ||
                  budget.sharpness < profile.sharpness
              ? 'On this screen: {0} % sharpness · preload: {1} · up to {2} MiB (limited by memory)'
              : 'On this screen: {0} % sharpness · preload: {1} · up to {2} MiB',
          arguments: [
            (budget.sharpness * 100).round(),
            AppStrings.of(context).quantity(budget.preloadScreens, 'screen'),
            profile.memoryMiB,
          ],
          key: const Key('webtoon-quality-estimate'),
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
