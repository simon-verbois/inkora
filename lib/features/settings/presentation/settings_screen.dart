import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_dropdown.dart';
import '../../../app/widgets/ink_screen_header.dart';
import '../../../app/widgets/ink_search_field.dart';
import '../../../app/widgets/ink_settings_section.dart';
import '../../../app/widgets/ink_slider.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../offline/presentation/download_settings_panel.dart';
import '../../../reader/data/reader_store.dart';
import '../../../reader/presentation/reader_settings_sheet.dart';
import '../../connection/application/session_controller.dart';
import '../../diagnostics/diagnostics_panel.dart';
import '../../library/domain/catalogue.dart';
import '../application/ui_preferences_provider.dart';
import '../domain/ui_preferences.dart';
import 'about_content.dart';
import 'appearance_picker.dart';
import 'gesture_settings.dart';
import 'image_enhancement_control.dart';
import 'info_card_settings.dart';
import 'language_settings.dart';
import 'library_defaults_screen.dart';
import 'servers_screen.dart';
import 'settings_adaptive_layout.dart';
import 'settings_navigation.dart';
import 'settings_sections.dart';
import 'settings_transfer_panel.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({
    super.key,
    this.section,
    this.embedded = false,
    this.onSaved,
    this.editorKey,
  });
  final GlobalKey<ReaderSettingsSheetState>? editorKey;
  final bool embedded;
  final VoidCallback? onSaved;
  final String? section;
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _saving = false;
  String _query = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _searchChanged(String text) {
    final query = text.toLowerCase().trim();
    if (query != _query) setState(() => _query = query);
  }

  void _searchCleared() {
    _search.clear();
    if (_query.isNotEmpty) setState(() => _query = '');
  }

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
    final wide = SettingsPaneScope.wideOf(context);
    final section = widget.section ?? (wide ? 'servers' : null);
    if (section == 'servers') return const ServersScreen();
    if (section == null) {
      return Scaffold(
        extendBodyBehindAppBar: true,
        appBar: InkScreenHeader(
          title: const LText('Settings'),
          fadeBehind: true,
          actions: [
            InkHeaderSearch(
              controller: _search,
              hint: 'Search settings',
              triggerKey: const Key('settings-search-toggle'),
              fieldKey: const Key('settings-search'),
              onChanged: _searchChanged,
              onClear: _searchCleared,
            ),
          ],
        ),
        body: InkContent(
          maxWidth: InkoraLayout.maxSettingsWidth,
          child: CustomScrollView(
            key: const Key('settings-index-scroll'),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  InkoraLayout.settingsPageInset,
                  InkScreenHeader.extent + InkSpace.xs,
                  InkoraLayout.settingsPageInset,
                  InkoraLayout.settingsPagePadding.bottom +
                      MediaQuery.paddingOf(context).bottom,
                ),
                sliver: SliverList.list(
                  children: settingsMenu(
                    context,
                    query: _query,
                    entry: (entry, path) => InkSettingsRow(
                      key: ValueKey('settings-entry-${entry.id}'),
                      icon: entry.icon,
                      title: context.tr(entry.title),
                      subtitle: path ?? entry.description,
                      onTap: () => context.push('/settings/${entry.id}'),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final data = ref.watch(uiPreferencesProvider);
    final preferences = data.asData?.value ?? const UiPreferences();
    if (section == 'reading') {
      return const LibraryDefaultsScreen();
    }
    if (section == 'reading-defaults' || section == 'quality') {
      final account = ref.watch(
        sessionProvider.select((state) => state.session?.accountId),
      );
      final database = ref.watch(settingsDatabaseProvider);
      return SettingsPage(
        title: LText(
          section == 'quality'
              ? settingsSectionTitle(section)
              : 'Global defaults',
        ),
        embedded: widget.embedded,
        detail: section == 'reading-defaults',
        child: Builder(
          builder: (pageContext) => SettingsContentInset.pad(
            pageContext,
            database.when(
              error: (_, _) => const Center(
                child: InkEmptyState(
                  icon: InkIcons.warningCircle,
                  title: 'Unable to open reading preferences.',
                ),
              ),
              loading: () => const Align(
                alignment: Alignment.topCenter,
                child: LinearProgressIndicator(),
              ),
              data: (database) => account == null
                  ? const Align(
                      alignment: Alignment.topCenter,
                      child: LinearProgressIndicator(),
                    )
                  : ReaderSettingsSheet(
                      key: widget.editorKey ?? ValueKey(account),
                      store: ReaderStore(database, account),
                      qualityOnly: section == 'quality',
                      upscalingControls: section == 'quality'
                          ? const ImageEnhancementControl()
                          : null,
                      onSaved: widget.onSaved,
                    ),
            ),
          ),
        ),
      );
    }
    return SettingsPage(
      title: LText(settingsSectionTitle(section)),
      embedded: widget.embedded,
      child: Builder(
        builder: (context) => ListView(
          padding: SettingsContentInset.padding(context),
          children: [
            if (data.hasError)
              const Padding(
                padding: EdgeInsets.only(bottom: InkSpace.md),
                child: LText(
                  'Saved appearance unavailable. Default settings are active.',
                ),
              ),
            if (section == 'appearance') ...[
              InkSettingsSection(
                first: true,
                title: 'Application theme',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppearancePicker(
                      preferences: preferences,
                      onSelect: _saving || !data.hasValue
                          ? null
                          : (value) => _save(
                              (current) => current.copyWith(appearance: value),
                            ),
                      onSystemLightSelect: _saving || !data.hasValue
                          ? null
                          : (value) => _save(
                              (current) =>
                                  current.copyWith(systemLightTheme: value),
                            ),
                      onSystemDarkSelect: _saving || !data.hasValue
                          ? null
                          : (value) => _save(
                              (current) =>
                                  current.copyWith(systemDarkTheme: value),
                            ),
                    ),
                    const SizedBox(height: InkSpace.lg),
                    const LText(
                      'Reader backgrounds are configured separately in Reading.',
                    ),
                  ],
                ),
              ),
              InkSettingsSection(
                title: 'Libraries',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkDropdown<bool>(
                      key: const Key('catalogue-layout'),
                      value: preferences.catalogueListView,
                      decoration: InputDecoration(
                        labelText: context.tr('Layout'),
                      ),
                      items: const [
                        InkDropdownOption(
                          value: false,
                          child: LText('Show grid'),
                        ),
                        InkDropdownOption(
                          value: true,
                          child: LText('Show list'),
                        ),
                      ],
                      onChanged: _saving || !data.hasValue
                          ? null
                          : (value) {
                              if (value != preferences.catalogueListView) {
                                _save(
                                  (p) => p.copyWith(catalogueListView: value),
                                );
                              }
                            },
                    ),
                    const SizedBox(height: InkSpace.lg),
                    const LText('Home covers per row'),
                    const SizedBox(height: InkSpace.lg),
                    _HomeCoverCount(
                      key: const Key('home-portrait-columns'),
                      label: 'Portrait',
                      choices: const [2, 3, 4],
                      selected: preferences.homePortraitColumns,
                      onChanged: _saving || !data.hasValue
                          ? null
                          : (value) => _save(
                              (current) =>
                                  current.copyWith(homePortraitColumns: value),
                            ),
                    ),
                    const SizedBox(height: InkSpace.lg),
                    _HomeCoverCount(
                      key: const Key('home-landscape-columns'),
                      label: 'Landscape',
                      choices: const [5, 6, 7],
                      selected: preferences.homeLandscapeColumns,
                      onChanged: _saving || !data.hasValue
                          ? null
                          : (value) => _save(
                              (current) =>
                                  current.copyWith(homeLandscapeColumns: value),
                            ),
                    ),
                  ],
                ),
              ),
              InkSettingsSection(
                title: 'Series page',
                child: InfoCardEditor(
                  kind: CatalogueKind.series,
                  config: preferences.seriesInfoCard,
                  onChanged: _saving || !data.hasValue
                      ? null
                      : (value) =>
                            _save((p) => p.copyWith(seriesInfoCard: value)),
                ),
              ),
              InkSettingsSection(
                title: 'Book page',
                child: InfoCardEditor(
                  kind: CatalogueKind.book,
                  config: preferences.bookInfoCard,
                  onChanged: _saving || !data.hasValue
                      ? null
                      : (value) =>
                            _save((p) => p.copyWith(bookInfoCard: value)),
                ),
              ),
            ],
            if (section == 'gestures')
              GestureSettings(showTitle: widget.embedded && !wide),
            if (section == 'language')
              LanguageSettings(showTitle: widget.embedded && !wide),
            if (section == 'transfer') const SettingsTransferPanel(),
            if (section == 'downloads') const DownloadSettingsPanel(),
            if (section == 'accessibility')
              InkSettingsSection(
                first: true,
                title: "Reading comfort",
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkSlider(
                      sliderKey: const Key('interface-text-scale'),
                      label: context.tr('Interface text size'),
                      value: preferences.textScale,
                      min: UiPreferences.minTextScale,
                      max: UiPreferences.maxTextScale,
                      divisions: 9,
                      enabled: !_saving,
                      formatValue: (value) =>
                          context.tr('{0} %', [(value * 100).round()]),
                      onCommitted: (value) => _save(
                        (current) => current.copyWith(textScale: value),
                      ),
                    ),
                    const LText(
                      'Applied in addition to your device text size.',
                    ),
                    const SizedBox(height: InkSpace.lg),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const LText('Reduce motion'),
                      subtitle: const LText(
                        'Disable theme and navigation transition animations.',
                      ),
                      value: preferences.reduceMotion,
                      onChanged: _saving
                          ? null
                          : (value) => _save(
                              (current) =>
                                  current.copyWith(reduceMotion: value),
                            ),
                    ),
                    const SizedBox(height: InkSpace.lg),
                    const LText(
                      'Navigation uses labels and icons. Reading controls appear on a single tap.',
                    ),
                  ],
                ),
              ),
            if (section == 'diagnostics') const DiagnosticsPanel(),
            if (section == 'about') const AboutContent(),
          ],
        ),
      ),
    );
  }
}

class _HomeCoverCount extends StatelessWidget {
  const _HomeCoverCount({
    super.key,
    required this.label,
    required this.choices,
    required this.selected,
    required this.onChanged,
  });
  final String label;
  final List<int> choices;
  final int selected;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) => InkDropdown<int>(
    value: selected,
    decoration: InputDecoration(labelText: context.tr(label)),
    items: [
      for (final value in choices)
        InkDropdownOption(value: value, child: Text('$value')),
    ],
    onChanged: onChanged == null
        ? null
        : (value) {
            if (value != selected) onChanged!(value);
          },
  );
}
