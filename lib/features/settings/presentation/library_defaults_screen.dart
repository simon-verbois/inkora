import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_settings_section.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../reader/data/reader_store.dart';
import '../../../reader/domain/reading_profiles.dart';
import '../../../reader/domain/reading_settings.dart';
import '../../../reader/presentation/reader_settings_sheet.dart';
import '../../connection/application/session_controller.dart';
import '../../library/application/catalogue_providers.dart';
import '../../library/domain/catalogue.dart';
import '../application/library_visibility_provider.dart';
import '../application/ui_preferences_provider.dart';
import 'reading_profile_widgets.dart';
import 'settings_adaptive_layout.dart';

class LibraryDefaultsScreen extends ConsumerStatefulWidget {
  const LibraryDefaultsScreen({
    super.key,
    this.libraryId,
    this.embedded = false,
    this.onLibrarySelected,
    this.onSaved,
    this.editorKey,
  });
  final bool embedded;
  final String? libraryId;
  final ValueChanged<String>? onLibrarySelected;
  final VoidCallback? onSaved;
  final GlobalKey<ReaderSettingsSheetState>? editorKey;
  @override
  ConsumerState<LibraryDefaultsScreen> createState() =>
      _LibraryDefaultsScreenState();
}

class _LibraryDefaultsScreenState extends ConsumerState<LibraryDefaultsScreen> {
  static const _query = CatalogueQuery(
    kind: CatalogueKind.library,
    showUnavailable: false,
  );
  final _scroll = ScrollController();
  ReaderStore? _store;
  Stream<Map<String, ReadingOverrides>>? _defaults;
  Stream<List<ReadingProfile>>? _profiles;
  var _ownEditorKey = GlobalKey<ReaderSettingsSheetState>();
  GlobalKey<ReaderSettingsSheetState> get _editorKey =>
      widget.editorKey ?? _ownEditorKey;
  @override
  void initState() {
    super.initState();
    _scroll.addListener(_more);
  }

  void _more() {
    if (widget.libraryId == null &&
        _scroll.hasClients &&
        _scroll.position.extentAfter < _scroll.position.viewportDimension) {
      ref.read(catalogueFeedProvider(_query)).asData?.value?.loadMore();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(
      sessionProvider.select((state) => state.session?.accountId),
    );
    final visibility = ref.watch(libraryVisibilityProvider).asData?.value;
    final libraryId = widget.libraryId;
    final libraries = libraryId == null
        ? ref.watch(catalogueFeedStateProvider(_query))
        : null;
    if (libraryId == null) {
      ref.listen(catalogueFeedStateProvider(_query), (_, next) {
        if (next.asData?.value.loading == false) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _more();
          });
        }
      });
    }
    final refresh = libraryId == null
        ? ref.watch(catalogueRefreshProvider)
        : null;
    final library = libraryId == null
        ? null
        : ref.watch(catalogueItemProvider((CatalogueKind.library, libraryId)));
    final database = ref.watch(settingsDatabaseProvider);
    return SettingsPage(
      title: Text(
        library?.asData?.value?.title ??
            context.tr(
              libraryId == null ? 'Reading profiles' : 'Library defaults',
            ),
      ),
      embedded: widget.embedded,
      backLocation: libraryId == null ? '/settings' : '/settings/reading',
      child: Builder(
        builder: (pageContext) => database.when(
          error: (_, _) => const InkEmptyState(
            icon: InkIcons.warningCircle,
            title: "Settings unavailable",
            message: "Unable to open saved reading settings.",
          ),
          loading: () => const Align(
            alignment: Alignment.topCenter,
            child: LinearProgressIndicator(),
          ),
          data: (database) {
            if (account == null) {
              return const Align(
                alignment: Alignment.topCenter,
                child: LinearProgressIndicator(),
              );
            }
            if (_store?.database != database || _store?.accountId != account) {
              _store = ReaderStore(database, account);
              _defaults = _store!.libraryDefaults();
              _profiles = _store!.customProfiles();
              _ownEditorKey = GlobalKey<ReaderSettingsSheetState>();
            }
            if (libraryId != null) {
              // The editor scrolls beneath the header with its own inset.
              return ReaderSettingsSheet(
                key: _editorKey,
                showScope: false,
                showMode: false,
                showLibraryApply: !widget.embedded,
                store: _store!,
                libraryId: libraryId,
                onSaved: widget.onSaved,
                header: LibraryProfilePicker(
                  store: _store!,
                  libraryId: libraryId,
                  // The editor read the library before the profile changed.
                  onChanged: () => unawaited(
                    _editorKey.currentState?.reload() ?? Future<void>.value(),
                  ),
                ),
              );
            }
            return StreamBuilder<Map<String, ReadingOverrides>>(
              stream: _defaults,
              builder: (context, defaults) {
                final items =
                    (libraries?.asData?.value.page.items ??
                            const <CatalogueItem>[])
                        .where(
                          (item) =>
                              visibility == null ||
                              visibility.contains(item.id),
                        )
                        .toList(growable: false);
                final firstPublicationPending =
                    libraries?.asData?.value.page.lastUpdated == null &&
                    (refresh?.isLoading == true ||
                        refresh?.asData?.value.busy == true);
                if (libraries?.hasError == true ||
                    defaults.hasError ||
                    (items.isEmpty &&
                        (refresh?.hasError == true ||
                            refresh?.asData?.value.message != null))) {
                  final error = InkEmptyState(
                    icon: InkIcons.warningCircle,
                    title: "Library defaults unavailable",
                    message: "Unable to load saved libraries or settings.",
                    label: "Retry",
                    action: () {
                      final repository = ref
                          .read(catalogueRepositoryProvider)
                          .asData
                          ?.value;
                      repository?.refresh();
                      ref.invalidate(catalogueFeedProvider(_query));
                      setState(() {
                        _defaults = _store!.libraryDefaults();
                        _profiles = _store!.customProfiles();
                      });
                    },
                  );
                  return error;
                }
                if ((!defaults.hasData && items.isNotEmpty) ||
                    (items.isEmpty &&
                        (firstPublicationPending ||
                            libraries?.isLoading == true ||
                            libraries?.asData?.value.loading == true))) {
                  return const Align(
                    alignment: Alignment.topCenter,
                    child: LinearProgressIndicator(),
                  );
                }
                if (items.isEmpty) {
                  return InkEmptyState(
                    icon: InkIcons.books,
                    title: "No saved libraries",
                    message: "Refresh the catalogue to manage your library defaults.",
                  );
                }
                return StreamBuilder<List<ReadingProfile>>(
                  stream: _profiles,
                  builder: (context, profiles) =>
                      _list(context, items, defaults.data, profiles.data ?? []),
                );
              },
            );
          },
        ),
      ),
    );
  }

  /// Subtitle of a library row: its profile, then whether the library adjusts
  /// it. Legacy libraries with only a reading mode show that mode.
  String _librarySubtitle(
    BuildContext context,
    ReadingOverrides? value,
    List<ReadingProfile> custom,
  ) {
    final profile = libraryProfile(value, custom);
    if (profile == null) {
      return value != null && hasLibraryCustomisation(value)
          ? context.tr('Custom settings')
          : context.tr('Uses app defaults');
    }
    final name = readingProfileName(context, profile);
    return hasLibraryCustomisation(value!, mode: value.profileId != null)
        ? '$name · ${context.tr('Customised')}'
        : name;
  }

  Future<void> _newProfile(List<ReadingProfile> custom) async {
    final store = _store;
    if (store == null) return;
    final request = await showNewReadingProfileSheet(context, custom: custom);
    if (request == null || !mounted) return;
    try {
      final base =
          ReadingProfile.builtInById(request.baseId) ??
          custom.where((profile) => profile.id == request.baseId).firstOrNull;
      final profile = await store.createProfile(
        request.name,
        from: base?.overrides,
      );
      if (mounted) {
        unawaited(
          context.push(
            '/settings/reading-profile/${Uri.encodeComponent(profile.id)}',
          ),
        );
      }
    } catch (_) {
      if (mounted) notifyInk(context, 'Unable to save the reading profile.');
    }
  }

  Widget _list(
    BuildContext context,
    List<CatalogueItem> items,
    Map<String, ReadingOverrides>? defaults,
    List<ReadingProfile> custom,
  ) {
    final header = <Widget>[
      const Padding(
        padding: EdgeInsets.only(bottom: InkSpace.lg),
        child: LText(
          'Choose a library to set its default reading profile and page settings. Specific series and book settings still take priority.',
        ),
      ),
      if (!widget.embedded)
        InkSettingsRow(
          key: const Key('library-defaults-global'),
          icon: InkIcons.slidersHorizontal,
          title: context.tr('Default for all libraries'),
          subtitle: 'Reading settings used wherever a library has no profile of its own',
          onTap: () => context.push('/settings/reading-defaults'),
        ),
      if (items.isEmpty) const LText('No saved libraries'),
    ];
    final footer = <Widget>[
      const InkSettingsHeading(title: 'Profiles'),
      const Padding(
        padding: EdgeInsets.only(bottom: InkSpace.sm),
        child: LText(
          'A profile is a reading template. Libraries that use it follow every change you make to it.',
        ),
      ),
      for (final profile in readingProfileChoices(custom))
        InkSettingsRow(
          key: ValueKey('reading-profile-${profile.id}'),
          icon: profile.builtIn ? InkIcons.bookmarks : InkIcons.bookOpen,
          title: readingProfileName(context, profile),
          subtitle: profile.builtIn
              ? '${context.tr('Built-in')} · ${readingProfileSummary(context, profile)}'
              : readingProfileSummary(context, profile),
          literalSubtitle: true,
          onTap: () => context.push(
            '/settings/reading-profile/${Uri.encodeComponent(profile.id)}',
          ),
        ),
      InkSettingsRow(
        key: const Key('reading-profile-new'),
        icon: InkIcons.plus,
        title: context.tr('New profile'),
        onTap: () => unawaited(_newProfile(custom)),
        trailing: const SizedBox.shrink(),
      ),
    ];
    final showProfiles = !widget.embedded;
    return ListView.builder(
      controller: _scroll,
      padding: InkoraLayout.settingsPagePadding,
      itemCount: items.length + (showProfiles ? 2 : 1),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: header,
          );
        }
        if (showProfiles && index == items.length + 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: footer,
          );
        }
        final item = items[index - 1];
        return InkSettingsRow(
          icon: InkIcons.books,
          title: item.title,
          subtitle: _librarySubtitle(context, defaults?[item.id], custom),
          literalSubtitle: true,
          onTap: () {
            if (widget.onLibrarySelected != null) {
              widget.onLibrarySelected!(item.id);
            } else {
              context.push(
                '/settings/library-defaults/${Uri.encodeComponent(item.id)}',
              );
            }
          },
        );
      },
    );
  }
}
