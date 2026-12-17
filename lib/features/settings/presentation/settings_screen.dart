import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_bottom_bar.dart';
import '../../../app/widgets/ink_divider.dart';
import '../../../app/widgets/ink_search_field.dart';
import '../../../app/widgets/ink_segmented.dart';
import '../../../app/widgets/ink_settings_section.dart';
import '../../../app/widgets/ink_slider.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../offline/presentation/download_settings_panel.dart';
import '../../../reader/data/reader_store.dart';
import '../../../reader/presentation/reader_settings_sheet.dart';
import '../../connection/application/session_controller.dart';
import '../../diagnostics/diagnostics_panel.dart';
import '../application/ui_preferences_provider.dart';
import '../domain/ui_preferences.dart';
import 'accessibility_extra_settings.dart';
import 'appearance_picker.dart';
import 'gesture_settings.dart';
import 'image_enhancement_control.dart';
import 'language_settings.dart';
import 'library_defaults_screen.dart';
import 'library_display_settings.dart';
import 'reader_device_settings.dart';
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
  final _searchHandle = InkSearchHandle();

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
    if (section == 'servers') {
      return ServersScreen(showBack: widget.section != null);
    }
    if (section == null) {
      return InkBottomBarSlot(
        actions: InkBottomBarActions(
          onSearch: _searchHandle.open,
          searchFocus: _searchHandle.focusNode,
          searchLabel: 'Search settings',
          searchKey: const Key('settings-search-toggle'),
        ),
        child: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              InkContent(
                maxWidth: InkoraLayout.maxSettingsWidth,
                child: CustomScrollView(
                  key: const Key('settings-index-scroll'),
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        InkoraLayout.settingsPageInset,
                        InkSpace.xs,
                        InkoraLayout.settingsPageInset,
                        MediaQuery.paddingOf(context).bottom,
                      ),
                      sliver: SliverList.list(
                        children: [
                          ...settingsMenu(
                            context,
                            query: _query,
                            groupInset: 0,
                            entry: (entry, path) => InkSettingsRow(
                              key: ValueKey('settings-entry-${entry.id}'),
                              icon: entry.icon,
                              title: context.tr(entry.title),
                              subtitle: path ?? entry.description,
                              onTap: () =>
                                  context.push('/settings/${entry.id}'),
                            ),
                          ),
                          if (_query.isEmpty) ...[
                            const InkDivider(height: InkSpace.sm),
                            InkSettingsRow(
                              key: const Key('settings-entry-about'),
                              icon: InkIcons.info,
                              title: context.tr('About Inkora'),
                              onTap: () => context.push('/about'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // The search bar opens from the bottom bar; its field has no
              // visible part of its own.
              Positioned(
                left: 0,
                top: 0,
                child: InkHeaderSearch(
                  controller: _search,
                  hint: 'Search settings',
                  fieldKey: const Key('settings-search'),
                  handle: _searchHandle,
                  showTrigger: false,
                  centered: true,
                  resultsBuilder: (context) {
                    final results = settingsMenu(
                      context,
                      query: _query,
                      groupInset: 0,
                      entry: (entry, path) => InkSettingsRow(
                        key: ValueKey('settings-result-${entry.id}'),
                        icon: entry.icon,
                        title: context.tr(entry.title),
                        subtitle: path ?? entry.description,
                        onTap: () => context.push('/settings/${entry.id}'),
                      ),
                    );
                    return InkSearchResults(
                      itemCount: results.length,
                      itemBuilder: (_, index) => results[index],
                    );
                  },
                  onChanged: _searchChanged,
                  onClear: _searchCleared,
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
        backLocation: section == 'reading-defaults'
            ? '/settings/reading'
            : '/settings',
        child: Builder(
          builder: (pageContext) => database.when(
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
                // The editor scrolls beneath the faded header with its own
                // inset; wrapping it in a second inset leaves an empty band.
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
      );
    }
    return SettingsPage(
      title: LText(settingsSectionTitle(section)),
      embedded: widget.embedded,
      child: Builder(
        builder: (context) => ListView(
          padding: InkoraLayout.settingsPagePadding,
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
                title: 'Navigation bar',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkSegmented<bool>(
                      key: const Key('navigation-bar-style'),
                      label: 'Bar style',
                      value: preferences.floatingNavigation,
                      options: const [
                        InkSegmentedOption(value: true, label: 'One UI'),
                        InkSegmentedOption(value: false, label: 'Material'),
                      ],
                      onChanged: _saving || !data.hasValue
                          ? null
                          : (value) => _save(
                              (current) =>
                                  current.copyWith(floatingNavigation: value),
                            ),
                    ),
                    const SizedBox(height: InkSpace.md),
                    const LText(
                      'One UI: floating capsules. Material: a bar attached to the bottom, with labels.',
                    ),
                  ],
                ),
              ),
            ],
            if (section == 'library-display') const LibraryDisplaySettings(),
            if (section == 'reader') const ReaderDeviceSettings(),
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
                        'Disable theme, navigation and page turn animations.',
                      ),
                      value: preferences.reduceMotion,
                      onChanged: _saving
                          ? null
                          : (value) => _save(
                              (current) =>
                                  current.copyWith(reduceMotion: value),
                            ),
                    ),
                  ],
                ),
              ),
            if (section == 'accessibility') const AccessibilityExtraSettings(),
            if (section == 'diagnostics') const DiagnosticsPanel(),
          ],
        ),
      ),
    );
  }
}
