import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_dropdown.dart';
import '../../../app/widgets/ink_settings_section.dart';
import '../../../app/widgets/ink_slider.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../reader/domain/reader_device_preferences.dart';
import '../application/ui_preferences_provider.dart';

/// Device-level reader settings: screen behavior while a book is open and how
/// taps turn pages. Each change is one preference write; the open reader (if
/// any) reacts through its own narrow `select`, never through a rebuild here.
class ReaderDeviceSettings extends ConsumerWidget {
  const ReaderDeviceSettings({super.key});

  /// Where the custom brightness slider starts when it is first switched on.
  static const initialBrightness = .6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reader = ref.watch(
      uiPreferencesProvider.select((value) => value.asData?.value.reader),
    );
    if (reader == null) {
      return const Center(child: CircularProgressIndicator());
    }
    Future<void> save(
      ReaderDevicePreferences Function(ReaderDevicePreferences) edit,
    ) async {
      try {
        await (await ref.read(
          uiPreferencesStoreProvider,
        )).update((current) => current.copyWith(reader: edit(current.reader)));
      } catch (_) {
        if (context.mounted) {
          notifyInk(context, 'Unable to save reader settings.');
        }
      }
    }

    final customBrightness = reader.brightness != null;
    final turnsPages = reader.edgeTap == ReaderEdgeTap.turnPage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkSettingsSection(
          first: true,
          title: 'Screen',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                key: const Key('reader-keep-screen-on'),
                contentPadding: EdgeInsets.zero,
                title: const LText('Keep screen on while reading'),
                subtitle: const LText(
                  'Stops the display from turning off while a book is open.',
                ),
                value: reader.keepScreenOn,
                onChanged: (value) =>
                    save((current) => current.copyWith(keepScreenOn: value)),
              ),
              const SizedBox(height: InkSpace.lg),
              InkDropdown<ReaderOrientation>(
                key: const Key('reader-orientation'),
                value: reader.orientation,
                decoration: InputDecoration(
                  labelText: context.tr('Orientation'),
                  helperText: context.tr('Applies only while a book is open.'),
                ),
                items: [
                  for (final value in ReaderOrientation.values)
                    InkDropdownOption(
                      key: ValueKey('reader-orientation-${value.name}'),
                      value: value,
                      child: LText(readerOrientationLabel(value)),
                    ),
                ],
                onChanged: (value) {
                  if (value != reader.orientation) {
                    save((current) => current.copyWith(orientation: value));
                  }
                },
              ),
              const SizedBox(height: InkSpace.lg),
              SwitchListTile(
                key: const Key('reader-custom-brightness'),
                contentPadding: EdgeInsets.zero,
                title: const LText('Custom brightness'),
                subtitle: const LText(
                  'Use your own brightness while reading instead of the system one.',
                ),
                value: customBrightness,
                onChanged: (value) => save(
                  (current) => value
                      ? current.copyWith(brightness: initialBrightness)
                      : current.copyWith(systemBrightness: true),
                ),
              ),
              if (customBrightness)
                InkSlider(
                  sliderKey: const Key('reader-brightness'),
                  label: context.tr('Brightness'),
                  value: reader.brightness!.clamp(
                    ReaderDevicePreferences.minBrightness,
                    1.0,
                  ),
                  min: ReaderDevicePreferences.minBrightness,
                  max: 1,
                  divisions: 19,
                  formatValue: (value) =>
                      context.tr('{0} %', [(value * 100).round()]),
                  onCommitted: (value) => save(
                    (current) => current.copyWith(
                      brightness: value.clamp(
                        ReaderDevicePreferences.minBrightness,
                        1.0,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        InkSettingsSection(
          title: 'Page turning',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkDropdown<ReaderEdgeTap>(
                key: const Key('reader-edge-tap'),
                value: reader.edgeTap,
                decoration: InputDecoration(
                  labelText: context.tr('Tap on screen edges'),
                  helperText: context.tr(
                    'Applies to comics, manga and webtoons. The reserved back edges never react.',
                  ),
                  helperMaxLines: 3,
                ),
                items: [
                  for (final value in ReaderEdgeTap.values)
                    InkDropdownOption(
                      key: ValueKey('reader-edge-tap-${value.name}'),
                      value: value,
                      child: LText(readerEdgeTapLabel(value)),
                    ),
                ],
                onChanged: (value) {
                  if (value != reader.edgeTap) {
                    save((current) => current.copyWith(edgeTap: value));
                  }
                },
              ),
              const SizedBox(height: InkSpace.sm),
              SwitchListTile(
                key: const Key('reader-reverse-edge-taps'),
                contentPadding: EdgeInsets.zero,
                title: const LText('Reverse tap sides'),
                subtitle: const LText(
                  'Swap which edge goes forward and which goes back.',
                ),
                value: reader.reverseEdgeTaps,
                onChanged: turnsPages
                    ? (value) => save(
                        (current) => current.copyWith(reverseEdgeTaps: value),
                      )
                    : null,
              ),
              SwitchListTile(
                key: const Key('reader-double-tap-zoom'),
                contentPadding: EdgeInsets.zero,
                title: const LText('Double-tap to zoom'),
                subtitle: const LText(
                  'Double-tap a comic page to zoom in, and again to fit it. Single taps wait a moment so the two can be told apart.',
                ),
                value: reader.doubleTapZoom,
                onChanged: (value) =>
                    save((current) => current.copyWith(doubleTapZoom: value)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String readerOrientationLabel(ReaderOrientation value) => switch (value) {
  ReaderOrientation.auto => 'Automatic',
  ReaderOrientation.portrait => 'Portrait',
  ReaderOrientation.landscape => 'Landscape',
};

String readerEdgeTapLabel(ReaderEdgeTap value) => switch (value) {
  ReaderEdgeTap.controls => 'Show controls',
  ReaderEdgeTap.turnPage => 'Turn the page',
};
