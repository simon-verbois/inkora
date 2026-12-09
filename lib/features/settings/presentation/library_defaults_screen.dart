import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../reader/data/reader_store.dart';
import '../../../reader/domain/reading_settings.dart';
import '../../../reader/presentation/reader_settings_sheet.dart';
import '../../connection/application/session_controller.dart';
import '../../library/application/catalogue_providers.dart';
import '../../library/domain/catalogue.dart';
import '../application/ui_preferences_provider.dart';
import 'library_visibility_panel.dart';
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
      detail: libraryId != null,
      child: Builder(
        builder: (pageContext) => database.when(
          error: (_, _) => SettingsContentInset.pad(
            pageContext,
            const InkEmptyState(
              icon: InkIcons.warningCircle,
              title: "Settings unavailable",
              message: "Unable to open saved reading settings.",
            ),
          ),
          loading: () => SettingsContentInset.pad(
            pageContext,
            const Align(
              alignment: Alignment.topCenter,
              child: LinearProgressIndicator(),
            ),
          ),
          data: (database) {
            if (account == null) {
              return SettingsContentInset.pad(
                pageContext,
                const Align(
                  alignment: Alignment.topCenter,
                  child: LinearProgressIndicator(),
                ),
              );
            }
            if (_store?.database != database || _store?.accountId != account) {
              _store = ReaderStore(database, account);
              _defaults = _store!.libraryDefaults();
            }
            if (libraryId != null) {
              // The editor scrolls beneath the header with its own inset.
              return ReaderSettingsSheet(
                key: widget.editorKey ?? ValueKey((account, libraryId)),
                showScope: false,
                showLibraryApply: !widget.embedded,
                store: _store!,
                libraryId: libraryId,
                onSaved: widget.onSaved,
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
                      setState(() => _defaults = _store!.libraryDefaults());
                    },
                  );
                  return SettingsContentInset.pad(pageContext, error);
                }
                if ((!defaults.hasData && items.isNotEmpty) ||
                    (items.isEmpty &&
                        (firstPublicationPending ||
                            libraries?.isLoading == true ||
                            libraries?.asData?.value.loading == true))) {
                  return SettingsContentInset.pad(
                    pageContext,
                    const Align(
                      alignment: Alignment.topCenter,
                      child: LinearProgressIndicator(),
                    ),
                  );
                }
                if (items.isEmpty) {
                  return SettingsContentInset.pad(
                    pageContext,
                    InkEmptyState(
                      icon: InkIcons.books,
                      title: "No saved libraries",
                      message: "Refresh the catalogue to manage your library defaults.",
                    ),
                  );
                }
                return ListView.builder(
                  controller: _scroll,
                  padding: SettingsContentInset.padding(pageContext),
                  itemCount: items.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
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
                              onTap: () =>
                                  context.push('/settings/reading-defaults'),
                            ),
                          if (items.isEmpty) const LText('No saved libraries'),
                        ],
                      );
                    }
                    final item = items[index - 1];
                    final value = defaults.data?[item.id];
                    final profile = value?.mode;
                    final customized =
                        value?.toJson().entries.any(
                          (entry) =>
                              entry.key != 'libraryDefaults' &&
                              entry.value != null,
                        ) ??
                        false;
                    return InkSettingsRow(
                      icon: InkIcons.books,
                      title: item.title,
                      subtitle: profile == null
                          ? customized
                                ? 'Custom settings'
                                : 'Uses app defaults'
                          : switch (profile) {
                              ReadingMode.manga => 'Manga',
                              ReadingMode.comics => 'Comics',
                              ReadingMode.webtoon => 'Webtoon',
                              ReadingMode.ebook => 'Ebooks',
                            },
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
              },
            );
          },
        ),
      ),
    );
  }
}
