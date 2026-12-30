import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_ambient.dart';
import '../../../app/widgets/ink_screen_header.dart';
import '../../../app/widgets/ink_search_field.dart';
import '../../../app/widgets/ink_settings_card.dart';
import '../../../app/widgets/ink_settings_section.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../offline/presentation/download_settings_panel.dart';
import '../../../reader/data/reader_store.dart';
import '../../../reader/presentation/reader_settings_sheet.dart';
import '../../connection/application/session_controller.dart';
import '../../diagnostics/diagnostics_panel.dart';
import '../application/ui_preferences_provider.dart';
import '../domain/ui_preferences.dart';
import 'accessibility_settings.dart';
import 'appearance_picker.dart';
import 'gesture_settings.dart';
import 'image_enhancement_control.dart';
import 'language_settings.dart';
import 'library_defaults_screen.dart';
import 'library_display_settings.dart';
import 'preference_labels.dart';
import 'reader_device_settings.dart';
import 'servers_screen.dart';
import 'settings_adaptive_layout.dart';
import 'settings_navigation.dart';
import 'settings_preference_saving.dart';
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

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with SettingsPreferenceSaving<SettingsScreen> {
  String _query = '';
  final _search = TextEditingController();
  final _searchHandle = InkSearchHandle();

  /// Where each block of rows that has no page of its own starts, so a search
  /// result can scroll to it.
  final _anchors = {
    for (final section in settingsSections)
      if (!section.page) section.id: GlobalKey(),
  };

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

  void _showSearchResult(SettingsSection entry) {
    if (entry.page) {
      context.push('/settings/${entry.id}');
      return;
    }
    // Rows with no page of their own are on this page: close the search and
    // bring their block to the top.
    _searchHandle.close();
    final animate = !MediaQuery.disableAnimationsOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _anchors[entry.id]?.currentContext;
      if (target == null) return;
      Scrollable.ensureVisible(
        target,
        alignment: .02,
        duration: animate ? const Duration(milliseconds: 250) : Duration.zero,
        curve: Curves.easeOutCubic,
      );
    });
  }

  /// A row that opens the page of settings section [id]; [subtitle] defaults
  /// to the section's description.
  Widget _pageRow(String id, IconData icon, {String? value, String? subtitle}) {
    final section = settingsSections.firstWhere((value) => value.id == id);
    return InkSettingTile(
      key: ValueKey('settings-entry-$id'),
      icon: icon,
      title: context.tr(section.title),
      value: value,
      subtitle: subtitle,
      onTap: () => context.push('/settings/$id'),
    );
  }

  /// Who is signed in where, under the servers row.
  String _account() {
    final session = ref.watch(sessionProvider.select((s) => s.session));
    return session == null
        ? context.tr('Manage connections and choose your active server')
        : '${session.user.email} · ${session.endpoint.uri.host}';
  }

  /// The whole of Settings on one page: headings in the accent colour over
  /// glass cards. Common switches and choices are edited in place; heavier
  /// editors keep a page of their own.
  Widget _index(BuildContext context) {
    final preferences = ref.watch(uiPreferencesProvider).asData?.value;
    String? current(String Function(UiPreferences) value) =>
        preferences == null ? null : context.tr(value(preferences));
    return InkAmbient(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // The same toolbar as Home: the title and the search at the top right.
        extendBodyBehindAppBar: true,
        appBar: InkGlassToolbar(
          key: const Key('settings-header'),
          title: const InkToolbarTitle(LText('Settings')),
          actions: [
            InkHeaderSearch(
              controller: _search,
              hint: 'Search settings',
              fieldKey: const Key('settings-search'),
              triggerKey: const Key('settings-search-toggle'),
              handle: _searchHandle,
              centered: true,
              resultsBuilder: (context) => settingsSearchResults(
                context,
                query: _query,
                onSelected: _showSearchResult,
              ),
              onChanged: _searchChanged,
              onClear: _searchCleared,
            ),
          ],
        ),
        body: Builder(
          // The inset below the toolbar is only visible under the Scaffold.
          builder: (bodyContext) => InkContent(
            maxWidth: InkoraLayout.maxSettingsWidth,
            child: SingleChildScrollView(
              key: const Key('settings-index-scroll'),
              padding: EdgeInsets.fromLTRB(
                InkoraLayout.settingsPageInset,
                InkScreenHeader.bodyInset(bodyContext),
                InkoraLayout.settingsPageInset,
                InkSpace.xl + MediaQuery.paddingOf(bodyContext).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SettingsHeading(
                    SettingsGroup.account.label,
                    key: const ValueKey('settings-group-account'),
                    first: true,
                  ),
                  InkSettingsCard(
                    children: [
                      _pageRow(
                        'servers',
                        InkIcons.hardDrives,
                        subtitle: _account(),
                      ),
                    ],
                  ),
                  SettingsHeading(
                    SettingsGroup.reading.label,
                    key: const ValueKey('settings-group-reading'),
                  ),
                  InkSettingsCard(
                    children: [
                      _pageRow('reading', InkIcons.bookOpen),
                      _pageRow('quality', InkIcons.image),
                      _pageRow(
                        'gestures',
                        InkIcons.hand,
                        value: current(
                          (p) => gesturePresetLabel(p.gestures.preset),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: InkSpace.md),
                  KeyedSubtree(
                    key: _anchors['reader'],
                    child: const ReaderDeviceSettings(),
                  ),
                  SettingsHeading(
                    SettingsGroup.appearance.label,
                    key: const ValueKey('settings-group-appearance'),
                  ),
                  InkSettingsCard(
                    children: [
                      _pageRow(
                        'appearance',
                        InkIcons.palette,
                        value: current((p) => appearanceLabel(p.appearance)),
                      ),
                      _pageRow('library-display', InkIcons.squaresFour),
                      KeyedSubtree(
                        key: _anchors['language'],
                        child: const LanguageSettings(
                          showTitle: false,
                          detailed: false,
                        ),
                      ),
                    ],
                  ),
                  SettingsHeading(
                    'Accessibility',
                    key: _anchors['accessibility'],
                  ),
                  const AccessibilitySettings(),
                  SettingsHeading(
                    SettingsGroup.data.label,
                    key: const ValueKey('settings-group-data'),
                  ),
                  InkSettingsCard(
                    children: [
                      _pageRow('downloads', InkIcons.downloadSimple),
                      _pageRow('transfer', InkIcons.arrowsLeftRight),
                      _pageRow('diagnostics', InkIcons.shieldCheck),
                      InkSettingTile(
                        key: const Key('settings-entry-about'),
                        icon: InkIcons.info,
                        title: context.tr('About Inkora'),
                        onTap: () => context.push('/about'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = SettingsPaneScope.wideOf(context);
    final section = widget.section;
    if (section == 'servers') return const ServersScreen();
    if (section == null) return _index(context);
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
                      onSelect: savingPreferences || !data.hasValue
                          ? null
                          : (value) => savePreferences(
                              (current) => current.copyWith(appearance: value),
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: InkSpace.md),
              InkSettingsCard(
                children: [
                  SwitchListTile(
                    key: const Key('appearance-glass-effects'),
                    contentPadding: EdgeInsets.zero,
                    secondary: const InkSettingsIcon(InkIcons.magicWand),
                    title: const LText('Glass effects'),
                    subtitle: const LText(
                      'Blur, refraction and ambient light. Turn off to save battery and keep older devices smooth.',
                    ),
                    value: preferences.glassEffects,
                    onChanged: savingPreferences || !data.hasValue
                        ? null
                        : (value) => savePreferences(
                            (current) => current.copyWith(glassEffects: value),
                          ),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.all(InkSpace.md),
                child: LText(
                  'Reader backgrounds are configured separately in Reading.',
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
            if (section == 'accessibility') const AccessibilitySettings(),
            if (section == 'diagnostics') const DiagnosticsPanel(),
          ],
        ),
      ),
    );
  }
}
