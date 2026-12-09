import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_segmented.dart';
import '../../../app/widgets/ink_settings_section.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../library/domain/catalogue.dart';
import '../application/ui_preferences_provider.dart';
import '../domain/ui_preferences.dart';
import 'info_card_settings.dart';
import 'library_sort_setting.dart';

/// "Library display": how libraries are listed, how many covers Home shows per
/// row and what the information card of series and book pages contains.
class LibraryDisplaySettings extends ConsumerStatefulWidget {
  const LibraryDisplaySettings({super.key});
  @override
  ConsumerState<LibraryDisplaySettings> createState() =>
      _LibraryDisplaySettingsState();
}

class _LibraryDisplaySettingsState
    extends ConsumerState<LibraryDisplaySettings> {
  bool _saving = false;

  Future<void> _save(UiPreferences Function(UiPreferences) change) async {
    setState(() => _saving = true);
    try {
      await (await ref.read(uiPreferencesStoreProvider)).update(change);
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
    final data = ref.watch(uiPreferencesProvider);
    final preferences = data.asData?.value ?? const UiPreferences();
    final locked = _saving || !data.hasValue;
    final grid = !preferences.catalogueListView;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkSettingsSection(
          first: true,
          title: 'Libraries',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkSegmented<bool>(
                key: const Key('catalogue-layout'),
                label: 'Layout',
                value: preferences.catalogueListView,
                options: const [
                  InkSegmentedOption(value: false, label: 'Show grid'),
                  InkSegmentedOption(value: true, label: 'Show list'),
                ],
                onChanged: locked
                    ? null
                    : (value) =>
                          _save((p) => p.copyWith(catalogueListView: value)),
              ),
              const SizedBox(height: InkSpace.lg),
              const LibrarySortSetting(),
              const SizedBox(height: InkSpace.lg),
              const LText('Home covers per row'),
              if (!grid) ...[
                const SizedBox(height: InkSpace.xs),
                LText(
                  'Covers per row apply to the grid layout only.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: InkSpace.lg),
              InkSegmented<int>(
                key: const Key('home-portrait-columns'),
                label: 'Portrait',
                value: preferences.homePortraitColumns,
                options: const [
                  InkSegmentedOption(value: 2, label: '2'),
                  InkSegmentedOption(value: 3, label: '3'),
                  InkSegmentedOption(value: 4, label: '4'),
                ],
                onChanged: locked || !grid
                    ? null
                    : (value) =>
                          _save((p) => p.copyWith(homePortraitColumns: value)),
              ),
              const SizedBox(height: InkSpace.lg),
              InkSegmented<int>(
                key: const Key('home-landscape-columns'),
                label: 'Landscape',
                value: preferences.homeLandscapeColumns,
                options: const [
                  InkSegmentedOption(value: 5, label: '5'),
                  InkSegmentedOption(value: 6, label: '6'),
                  InkSegmentedOption(value: 7, label: '7'),
                ],
                onChanged: locked || !grid
                    ? null
                    : (value) =>
                          _save((p) => p.copyWith(homeLandscapeColumns: value)),
              ),
            ],
          ),
        ),
        InkSettingsSection(
          title: 'Series page',
          child: InfoCardEditor(
            kind: CatalogueKind.series,
            config: preferences.seriesInfoCard,
            onChanged: locked
                ? null
                : (value) => _save((p) => p.copyWith(seriesInfoCard: value)),
          ),
        ),
        InkSettingsSection(
          title: 'Book page',
          child: InfoCardEditor(
            kind: CatalogueKind.book,
            config: preferences.bookInfoCard,
            onChanged: locked
                ? null
                : (value) => _save((p) => p.copyWith(bookInfoCard: value)),
          ),
        ),
      ],
    );
  }
}
