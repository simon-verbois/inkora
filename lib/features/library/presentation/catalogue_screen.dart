import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_bottom_bar.dart' show InkNavDestination;
import '../../../app/widgets/ink_filter_bar.dart';
import '../../../app/widgets/ink_filter_group.dart';
import '../../../app/widgets/ink_screen_header.dart';
import '../../../app/widgets/ink_surface.dart';
import '../../../app/widgets/inkora_shell.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../connection/application/session_controller.dart';
import '../../settings/application/ui_preferences_provider.dart';
import '../../settings/domain/ui_preferences.dart';
import '../application/catalogue_providers.dart';
import '../application/saved_search_providers.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_filters.dart';
import '../domain/home_shelf.dart';
import '../domain/saved_catalogue_search.dart';
import 'browse_floating_tools.dart';
import 'catalogue_card.dart';
import 'catalogue_filters_sheet.dart';
import 'catalogue_grid.dart';
import 'catalogue_toolbar.dart';
import 'catalogue_widgets.dart';
import 'saved_searches_sheet.dart';
import 'volume_list.dart';
import 'volume_list_tile.dart';

part 'library_selector.dart';

class CatalogueScreen extends ConsumerStatefulWidget {
  const CatalogueScreen({
    required this.kind,
    this.libraryId,
    this.seriesId,
    this.groupKind,
    this.groupId,
    this.ordered = false,
    this.embedded = false,
    this.initialSort,
    this.initialFilters = const MetadataFilters(),
    this.homeSliver,
    super.key,
  });
  final CatalogueKind kind;
  final String? libraryId, seriesId, groupId;
  final CatalogueKind? groupKind;
  final bool ordered, embedded;
  final CatalogueSort? initialSort;

  /// Filters applied on open (a series page genre chip opens the catalogue
  /// filtered by that genre).
  final MetadataFilters initialFilters;

  /// The sections of Home for the selected chip (null: all of them). Only the
  /// global Home has them; a library shows its catalogue alone.
  final Widget Function(HomeShelf? shelf)? homeSliver;

  @override
  ConsumerState<CatalogueScreen> createState() => _CatalogueScreenState();
}

class _CatalogueScreenState extends ConsumerState<CatalogueScreen> {
  final _search = TextEditingController();
  final _searchHandle = InkSearchHandle();
  final _scroll = ScrollController();
  final _resultsScroll = ScrollController();
  Timer? _debounce;
  late CatalogueSort _sort;

  /// Set once the user picks a sort for this list (filters sheet or a saved
  /// search); until then the list follows the default sort of Settings.
  bool _sortChosen = false;
  late CatalogueKind _kind;
  String? _libraryId;
  String? _seriesId, _groupId;
  CatalogueKind? _groupKind;
  // What the search field holds (debounced). On a hosted page it only feeds
  // the overlay card; the page behind stays as it is.
  String _searchQuery = '';
  // The search a hosted page applies to its own list (a recalled saved
  // search); typing alone never changes the page behind the overlay.
  String _appliedSearch = '';
  HomeShelf? _homeShelf;
  int _initialWindowSize = 60;
  LocalCataloguePage? _sortingPage;
  String? _sortingAccount;
  String? _queryAccount;
  double? _filterMinimumExtent;
  final _filtersKey = GlobalKey();
  // Home filters: measured height, and whether they are shown. They slide
  // away while the list scrolls down and return as soon as it scrolls up.
  double _filtersExtent = 56;
  bool _filtersShown = true;
  double? _tailHeight;
  Widget? _tailSliver;
  bool _showUnavailable = false;
  MetadataFilters _metadataFilters = const MetadataFilters();

  /// The global Home: Komga's dashboard sections instead of a catalogue.
  bool get _home => widget.embedded && widget.libraryId == null;

  String get _pageSearch => widget.embedded ? _appliedSearch : _searchQuery;

  CatalogueQuery get _query => _queryFor(_pageSearch);

  /// The matches listed in the hosted search card.
  CatalogueQuery get _overlayQuery => _queryFor(_searchQuery);

  CatalogueQuery _queryFor(String search) => CatalogueQuery(
    kind: _kind,
    readingUnits: _kind == CatalogueKind.series,
    libraryId: _kind == CatalogueKind.book || _kind == CatalogueKind.series
        ? _libraryId
        : null,
    seriesId: _seriesId,
    groupKind: _groupKind,
    groupId: _groupId,
    search: search,
    sort: _sort,
    showUnavailable: _showUnavailable,
    filters: _metadataFilters,
    // Home lists its sections, not the catalogue: no window until a search.
    initialWindowSize: _home && search.isEmpty ? 1 : _initialWindowSize,
  );

  @override
  void initState() {
    super.initState();
    _reset();
    _scroll.addListener(_more);
    _resultsScroll.addListener(_moreResults);
  }

  void _reset() {
    _filterMinimumExtent = null;
    _homeShelf = null;
    _metadataFilters = widget.initialFilters;
    _initialWindowSize = 60;
    _sortingPage = null;
    _kind = widget.embedded ? CatalogueKind.series : widget.kind;
    _libraryId = widget.libraryId;
    _seriesId = widget.seriesId;
    _groupId = widget.groupId;
    _groupKind = widget.groupKind;
    _sortChosen = false;
    _sort =
        widget.initialSort ??
        (widget.ordered || widget.seriesId != null
            ? CatalogueSort.sequence
            : _followsDefaultSort
            ? _defaultSort(ref.read(uiPreferencesProvider).asData?.value)
            : CatalogueSort.title);
    _searchQuery = '';
    _appliedSearch = '';
    _search.clear();
    _showUnavailable = false;
  }

  /// Plain library lists open in the user's default sort; a series, group or
  /// a link that names its own sort keeps that order.
  bool get _followsDefaultSort =>
      widget.initialSort == null &&
      !widget.ordered &&
      widget.seriesId == null &&
      widget.groupId == null;

  static CatalogueSort _defaultSort(UiPreferences? preferences) =>
      preferences?.defaultCatalogueSort ?? CatalogueSort.title;

  @override
  void didUpdateWidget(CatalogueScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind ||
        oldWidget.embedded != widget.embedded ||
        oldWidget.libraryId != widget.libraryId ||
        oldWidget.seriesId != widget.seriesId ||
        oldWidget.groupId != widget.groupId ||
        oldWidget.groupKind != widget.groupKind ||
        oldWidget.ordered != widget.ordered ||
        oldWidget.initialSort != widget.initialSort ||
        oldWidget.initialFilters != widget.initialFilters) {
      _debounce?.cancel();
      _reset();
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  void _more() {
    if (!mounted ||
        !_scroll.hasClients ||
        !TickerMode.valuesOf(context).enabled ||
        (_home && _pageSearch.isEmpty)) {
      return;
    }
    if (_scroll.position.extentAfter < _scroll.position.viewportDimension * 2) {
      ref.read(catalogueFeedProvider(_query)).asData?.value?.loadMore();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    _resultsScroll.dispose();
    super.dispose();
  }

  void _change(VoidCallback change) {
    _filterMinimumExtent = null;
    setState(() {
      _sortingPage = null;
      _initialWindowSize = 60;
      change();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _quickFilters(
    MetadataFilters filters, {
    bool? showUnavailable,
    CatalogueSort? sort,
  }) {
    final current = ref.read(catalogueFeedStateProvider(_query)).asData?.value;
    setState(() {
      _sortingPage = current?.page ?? _sortingPage;
      _sortingAccount = ref.read(sessionProvider).session?.accountId;
      _initialWindowSize = _sortingPage?.items.length ?? 60;
      if (widget.embedded && _scroll.hasClients) {
        _filterMinimumExtent =
            _scroll.offset + _scroll.position.viewportDimension;
      }
      _metadataFilters = filters;
      _showUnavailable = showUnavailable ?? _showUnavailable;
      if (sort != null && sort != _sort) _sortChosen = true;
      _sort = sort ?? _sort;
    });
  }

  Widget _filterSpace(BuildContext context, SliverConstraints constraints) {
    final height =
        ((_filterMinimumExtent ?? 0) - constraints.precedingScrollExtent).clamp(
          0.0,
          double.infinity,
        );
    if (_tailSliver == null || _tailHeight != height) {
      _tailHeight = height;
      _tailSliver = SliverToBoxAdapter(child: SizedBox(height: height));
    }
    return _tailSliver!;
  }

  /// Keystrokes never rebuild the screen: the field owns its clear button and
  /// the query changes once per 180-ms pause.
  void _moreResults() {
    if (!_resultsScroll.hasClients) return;
    final position = _resultsScroll.position;
    if (position.extentAfter < position.viewportDimension * 2) {
      ref.read(catalogueFeedProvider(_overlayQuery)).asData?.value?.loadMore();
    }
  }

  /// Matches listed inside the search card of the hosted Home.
  Widget _searchResults(
    BuildContext context,
    List<CatalogueItem> items, {
    required bool loading,
    required bool hasMore,
  }) {
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(InkSpace.xl),
        child: Center(
          child: loading
              ? const CircularProgressIndicator()
              : const LText('No matching books', key: Key('search-no-results')),
        ),
      );
    }
    return InkSearchResults(
      controller: _resultsScroll,
      label: hasMore
          ? null
          : AppStrings.of(context).quantity(items.length, 'book'),
      itemCount: items.length,
      itemBuilder: (_, index) => CatalogueSearchRow(item: items[index]),
    );
  }

  void _searchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      final query = value.trim();
      if (!mounted || query == _searchQuery) return;
      // A hosted page keeps its list: only the overlay card follows the text.
      if (widget.embedded) {
        setState(() => _searchQuery = query);
      } else {
        _change(() => _searchQuery = query);
      }
    });
  }

  void _selectLibrary((String?,) result) {
    if (result.$1 == _libraryId) return;
    _change(() {
      _libraryId = result.$1;
      _metadataFilters = const MetadataFilters();
      if (_kind != CatalogueKind.book && _kind != CatalogueKind.series) {
        _kind = CatalogueKind.series;
      }
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    if (_pageSearch.isNotEmpty) {
      _change(() {
        _searchQuery = '';
        _appliedSearch = '';
      });
    } else if (_searchQuery.isNotEmpty) {
      setState(() => _searchQuery = '');
    }
  }

  Future<void> _savedSearches() async {
    _debounce?.cancel();
    // Include the last typed characters even before the search debounce fires.
    if (_pageSearch != _search.text.trim()) {
      _change(() {
        _searchQuery = _search.text.trim();
        if (widget.embedded) _appliedSearch = _searchQuery;
      });
    }
    final store = await ref.read(savedSearchStoreProvider.future);
    if (store == null) return;
    final account = store.accountId;
    bool current() =>
        mounted &&
        ref.read(sessionProvider).phase == SessionPhase.ready &&
        ref.read(sessionProvider).session?.accountId == account;
    if (!mounted || !current()) return;
    final saved = await showInkPopup<SavedCatalogueSearch>(
      context: context,
      child: SavedSearchesSheet(
        store: store,
        query: _query,
        isCurrent: current,
      ),
    );
    if (saved == null || !current()) return;
    _change(() {
      final query = saved.query;
      _kind = query.kind;
      _libraryId = widget.embedded ? widget.libraryId : query.libraryId;
      _seriesId = query.seriesId;
      _groupId = query.groupId;
      _groupKind = query.groupKind;
      _sortChosen = true;
      _sort = query.sort;
      _showUnavailable = query.showUnavailable;
      _metadataFilters = query.filters;
      _searchQuery = query.search;
      _appliedSearch = query.search;
      _search.text = query.search;
    });
  }

  Future<void> _filters() async {
    final query = _query;
    final repository = ref.read(catalogueRepositoryProvider.future);
    final options = repository.then(
      (repository) =>
          repository?.store.facets(query) ??
          Future.value(<CatalogueFacet, List<String>>{}),
    );
    // One indexed COUNT per settled draft (the sheet debounces changes).
    Future<int> count(MetadataFilters filters, bool showUnavailable) =>
        repository.then(
          (repository) =>
              repository?.store.count(
                CatalogueQuery(
                  kind: query.kind,
                  readingUnits: query.readingUnits,
                  libraryId: query.libraryId,
                  seriesId: query.seriesId,
                  groupKind: query.groupKind,
                  groupId: query.groupId,
                  search: query.search,
                  showUnavailable: showUnavailable,
                  filters: filters,
                ),
              ) ??
              Future.value(0),
        );
    var sort = _sort;
    var openSavedSearches = false;
    var openLibraryChoice = false;
    final libraryChoice =
        !widget.embedded && _seriesId == null && _groupId == null;
    final libraryTitle = _libraryTitle(
      ref.read(cataloguePageProvider(_librariesQuery)),
    );
    final result = await showInkPopup<CatalogueFilterResult>(
      context: context,
      child: CatalogueFiltersSheet(
        showUnavailable: _showUnavailable,
        filters: _metadataFilters,
        showReadingFilters:
            _kind == CatalogueKind.book || _kind == CatalogueKind.series,
        options: options,
        count: count,
        catalogueRows: [
          // The library is also chosen here, not only from the header.
          if (libraryChoice)
            Builder(
              builder: (panelContext) => InkFilterRow(
                key: const Key('filters-library'),
                icon: InkIcons.books,
                title: 'Library',
                value: libraryTitle ?? panelContext.tr('All libraries'),
                onTap: () {
                  openLibraryChoice = true;
                  Navigator.pop(panelContext);
                },
              ),
            ),
          StatefulBuilder(
            builder: (panelContext, update) => InkSortButton<CatalogueSort>(
              key: const Key('catalogue-sort'),
              row: true,
              value: sort,
              options: catalogueSortOptions(
                sequence: _groupId != null || _seriesId != null,
                groupOrder: _groupId != null,
              ),
              onSelected: (value) => update(() => sort = value),
            ),
          ),
          Builder(
            builder: (panelContext) => InkFilterRow(
              key: const Key('catalogue-saved-searches'),
              icon: InkIcons.bookmarks,
              title: 'Saved searches',
              onTap: () {
                openSavedSearches = true;
                Navigator.pop(panelContext);
              },
            ),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (openSavedSearches) {
      await _savedSearches();
      return;
    }
    if (openLibraryChoice) {
      // Choose, then come back to the panel scoped to the new library.
      await _chooseLibrary();
      if (mounted) await _filters();
      return;
    }
    if (result == null) return;
    _quickFilters(
      result.filters,
      showUnavailable: result.showUnavailable,
      sort: sort,
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(
      sessionProvider.select((state) => state.session?.accountId),
    );
    if (_queryAccount != null && _queryAccount != account) {
      _debounce?.cancel();
      _reset();
    }
    _queryAccount = account;
    // The saved default can load after this list opened, or change while it is
    // open: follow it until the user picks a sort here.
    ref.listen(
      uiPreferencesProvider.select(
        (value) => value.asData?.value.defaultCatalogueSort,
      ),
      (_, next) {
        if (next != null &&
            _followsDefaultSort &&
            !_sortChosen &&
            next != _sort) {
          _change(() => _sort = next);
        }
      },
    );
    if (_sortingAccount != account) _sortingPage = null;
    final query = _query;
    final data = ref.watch(catalogueFeedStateProvider(query));
    ref.listen(catalogueFeedStateProvider(query), (_, next) {
      if (next.asData?.value.loading == false) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _more();
          }
        });
      }
    });
    final state = data.asData?.value;
    if (state != null && !state.loading && !state.error) _sortingPage = null;
    final page = _sortingPage ?? state?.page;
    final items = page?.items ?? const <CatalogueItem>[];
    // The overlay card lists its own matches, so typing never touches `items`.
    final overlay = widget.embedded && _searchQuery.isNotEmpty
        ? ref.watch(catalogueFeedStateProvider(_overlayQuery))
        : null;
    final overlayState = overlay?.asData?.value;
    final libraries = ref.watch(
      cataloguePageProvider(
        const CatalogueQuery(
          kind: CatalogueKind.library,
          pageSize: 200,
          showUnavailable: false,
        ),
      ),
    );
    final window = MediaQuery.sizeOf(context);
    final homeColumns = widget.embedded
        ? ref.watch(
            uiPreferencesProvider.select(
              (value) => (value.asData?.value ?? const UiPreferences())
                  .homeColumnsFor(window.width, window.height),
            ),
          )
        : null;
    final volumesOnly =
        _kind == CatalogueKind.book && !items.any((item) => item.isEbook);
    final listView = ref.watch(
      uiPreferencesProvider.select(
        (value) => value.asData?.value.catalogueListView ?? false,
      ),
    );
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final colors = Theme.of(context).colorScheme;
    final cataloguePadding = EdgeInsets.fromLTRB(
      16,
      widget.embedded && window.width >= 840 && window.width > window.height
          ? 4
          : 16,
      16,
      16,
    );
    final librarySelection = _seriesId == null && _groupId == null;
    // The global home and individual library use the same catalogue layout.
    final hosted = widget.embedded;
    final search = InkHeaderSearch(
      key: const Key('catalogue-search'),
      controller: _search,
      hint: 'Search saved catalogue',
      handle: _searchHandle,
      showTrigger: true,
      centered: hosted,
      resultsBuilder: hosted
          ? (context) => _searchResults(
              context,
              overlayState?.page.items ?? const <CatalogueItem>[],
              loading:
                  overlay == null ||
                  overlay.isLoading ||
                  overlayState?.loading == true,
              hasMore: overlayState?.hasMore == true,
            )
          : null,
      onChanged: _searchChanged,
      onClear: _clearSearch,
    );
    final libraryTitle = hosted && widget.libraryId != null
        ? ref
              .watch(
                catalogueItemProvider((
                  CatalogueKind.library,
                  widget.libraryId!,
                )),
              )
              .asData
              ?.value
              ?.title
        : null;
    // Home lists its sections; a library shows its catalogue alone. A search
    // always shows the matching catalogue entries.
    final showShelves =
        _home && _pageSearch.isEmpty && widget.homeSliver != null;
    final showCatalogue = !showShelves;
    final screen = Scaffold(
      // Content scrolls beneath the header's fade, as in Settings.
      extendBodyBehindAppBar: hosted || !widget.embedded,
      // Home and every browse page share these floating tools.
      floatingActionButton: hosted
          ? null
          : BrowseFloatingTools(
              onFilters: _filters,
              filtersActive: !_metadataFilters.isEmpty,
              library: librarySelection ? _libraryButton(libraries) : null,
            ),
      appBar: hosted
          ? InkGlassToolbar(
              key: const Key('home-header'),
              start: widget.libraryId == null ? InkSpace.sm : InkSpace.lg,
              title: widget.libraryId == null
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: InkSpace.sm,
                      children: [
                        ClipOval(
                          child: SvgPicture.asset(
                            'assets/branding/inkora-app-icon.svg',
                            width: 34,
                            height: 34,
                            excludeFromSemantics: true,
                          ),
                        ),
                        const Flexible(child: InkoraWordmark()),
                      ],
                    )
                  : InkToolbarTitle(
                      Text(libraryTitle ?? context.tr('Library')),
                    ),
              actions: [
                if (!_home)
                  IconButton(
                    key: const Key('catalogue-floating-filters'),
                    tooltip: context.tr('Filters'),
                    icon: Badge(
                      isLabelVisible: !_metadataFilters.isEmpty,
                      child: const Icon(InkIcons.slidersHorizontal),
                    ),
                    onPressed: _filters,
                  ),
                IconButton(
                  key: const Key('reading-history-action'),
                  tooltip: context.tr('History'),
                  icon: const Icon(InkIcons.clockCounterClockwise),
                  onPressed: () => context.go(InkNavDestination.history.path),
                ),
                search,
              ],
            )
          : InkScreenHeader(
              fadeBehind: true,
              actions: [search],
              title: LText(
                _kind == CatalogueKind.series ? 'Books' : catalogueLabel(_kind),
              ),
            ),
      body: Builder(
        // Read the inset below the Scaffold, which reports the header height.
        builder: (bodyContext) {
          // Home filters stay put above the list: they never scroll or follow
          // an overscroll, and pull-to-refresh starts below them.
          final toolbarInset = hosted
              ? InkScreenHeader.bodyInset(bodyContext)
              : 0.0;
          // Home filters stay put above the list: they never scroll or follow
          // an overscroll, and pull-to-refresh starts below them.
          final homeFilters = _home
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(
                    InkSpace.md,
                    0,
                    InkSpace.md,
                    InkSpace.sm,
                  ),
                  child: InkOverlaySurface(
                    stadium: true,
                    child: SingleChildScrollView(
                      key: const Key('home-filters'),
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: InkSpace.xs,
                      ),
                      child: Row(
                        spacing: InkSpace.xs,
                        children: [
                          for (final shelf in <HomeShelf?>[
                            null,
                            ...HomeShelf.values,
                          ])
                            ChoiceChip(
                              key: ValueKey(
                                'home-filter-${shelf?.name ?? 'all'}',
                              ),
                              label: LText(shelf?.label ?? 'All'),
                              selected: _homeShelf == shelf,
                              showCheckmark: false,
                              shape: const StadiumBorder(),
                              side: BorderSide.none,
                              color: WidgetStateProperty.resolveWith(
                                (states) =>
                                    states.contains(WidgetState.selected)
                                    ? colors.onSurface.withValues(alpha: .14)
                                    : Colors.transparent,
                              ),
                              labelStyle: TextStyle(
                                color: _homeShelf == shelf
                                    ? InkoraTheme.brandColorOf(context)
                                    : colors.onSurface,
                              ),
                              onSelected: (_) {
                                if (_homeShelf != shelf) {
                                  _change(() => _homeShelf = shelf);
                                }
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                )
              : null;
          final body = SafeArea(
            top: false,
            bottom: false,
            child: InkContent(
              maxWidth: widget.embedded
                  ? double.infinity
                  : InkoraLayout.maxContentWidth,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.embedded && window.width >= 600
                      ? (window.width * .0125).clamp(8.0, 24.0)
                      : 0,
                ),
                child: _withHomeFilters(
                  homeFilters,
                  toolbarInset,
                  RefreshIndicator(
                    edgeOffset: widget.embedded
                        ? toolbarInset + (_home ? _filtersExtent : 0)
                        : InkScreenHeader.bodyInset(bodyContext),
                    onRefresh: () => refreshCatalogue(ref),
                    child: CustomScrollView(
                      controller: _scroll,
                      // Stretch only the scroll viewport; header/actions live outside
                      // it. Reduced motion keeps refresh without the stretch effect.
                      scrollBehavior:
                          widget.embedded &&
                              MediaQuery.disableAnimationsOf(context)
                          ? ScrollConfiguration.of(context)
                                .copyWith(overscroll: false)
                          : null,
                      scrollCacheExtent: const ScrollCacheExtent.viewport(1),
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: widget.embedded
                                ? toolbarInset +
                                      (_home ? _filtersExtent : InkSpace.sm)
                                : InkScreenHeader.bodyInset(bodyContext),
                          ),
                        ),
                        const SliverToBoxAdapter(
                          child: CatalogueRefreshStatus(),
                        ),
                        if (showShelves) widget.homeSliver!(_homeShelf),
                        if (showCatalogue) ...[
                          if (items.isNotEmpty)
                            if (listView ||
                                volumesOnly ||
                                _kind == CatalogueKind.library ||
                                scale > 1.5)
                              SliverPadding(
                                padding: cataloguePadding,
                                sliver: volumesOnly
                                    ? VolumeList(
                                        key: const Key('catalogue-list'),
                                        itemCount: items.length,
                                        itemBuilder: (_, index) =>
                                            VolumeListTile(item: items[index]),
                                      )
                                    : SliverList.separated(
                                        key: const Key('catalogue-list'),
                                        itemCount: items.length,
                                        itemBuilder: (_, index) =>
                                            CatalogueItemTile(
                                              item: items[index],
                                            ),
                                        separatorBuilder: (_, _) =>
                                            const SizedBox(height: 8),
                                      ),
                              )
                            else
                              CatalogueGrid(
                                key: const Key('catalogue-grid'),
                                columns: homeColumns,
                                topPadding: cataloguePadding.top,
                                itemCount: items.length,
                                artwork: items,
                                coverOnly: hosted,
                                itemBuilder: (_, index) => InkCoverTile(
                                  item: items[index],
                                  overlay: hosted,
                                ),
                              )
                          else if (data.isLoading || state?.loading == true)
                            if (listView ||
                                volumesOnly ||
                                _kind == CatalogueKind.library ||
                                scale > 1.5)
                              const SliverToBoxAdapter(child: InkSkeletonList())
                            else
                              CatalogueGrid(
                                key: const Key('catalogue-skeleton'),
                                columns: homeColumns,
                                topPadding: cataloguePadding.top,
                                itemCount: 12,
                                coverOnly: hosted,
                                itemBuilder: hosted
                                    ? coverOnlySkeletonBuilder
                                    : coverSkeletonBuilder,
                              )
                          else
                            SliverToBoxAdapter(
                              child: InkEmptyState(
                                icon: data.hasError || state?.error == true
                                    ? InkIcons.cloudSlash
                                    : InkIcons.magnifyingGlassMinus,
                                title: data.hasError || state?.error == true
                                    ? 'Catalogue unavailable'
                                    : query.search.isNotEmpty ||
                                          !query.filters.isEmpty
                                    ? 'No matching books'
                                    : 'Nothing here yet',
                                message: page?.lastUpdated == null
                                    ? 'Connect and refresh to browse your catalogue offline.'
                                    : 'Try another library, category or search.',
                                action: data.hasError
                                    ? () => ref.invalidate(
                                        catalogueFeedProvider(query),
                                      )
                                    : state?.error == true
                                    ? () => ref
                                          .read(catalogueFeedProvider(query))
                                          .asData
                                          ?.value
                                          ?.retry()
                                    : null,
                                label: 'Retry',
                              ),
                            ),
                          if (items.isNotEmpty &&
                              (state?.loading == true ||
                                  state?.hasMore == true))
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Center(
                                  child: state?.error == true
                                      ? TextButton(
                                          onPressed: () => ref
                                              .read(
                                                catalogueFeedProvider(query),
                                              )
                                              .asData
                                              ?.value
                                              ?.retry(),
                                          child: const LText(
                                            'Retry loading books',
                                          ),
                                        )
                                      : state?.loading == true
                                      ? const LinearProgressIndicator()
                                      : const SizedBox(height: 24),
                                ),
                              ),
                            ),
                          if (items.isNotEmpty && state?.hasMore == false)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  16,
                                ),
                                child: Text(
                                  AppStrings.of(context)
                                      .quantity(page!.total, 'item'),
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            ),
                        ],
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: MediaQuery.paddingOf(context).bottom + 12,
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: BrowseToolsClearance(hosted: hosted),
                        ),
                        if (widget.embedded && _filterMinimumExtent != null)
                          SliverLayoutBuilder(builder: _filterSpace),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          return body;
        },
      ),
    );
    // The toolbar slides with the page between bottom bar destinations.
    return hosted ? InkoraShell.destinationBody(context, screen) : screen;
  }

  /// Lays the Home filters over the top of the list (the list reserves their
  /// height): they slide away while scrolling down and back on scrolling up.
  Widget _withHomeFilters(Widget? filters, double top, Widget scroller) {
    if (filters == null) return scroller;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = _filtersKey.currentContext?.findRenderObject();
      if (!mounted || box is! RenderBox || !box.hasSize) return;
      if ((box.size.height - _filtersExtent).abs() > .5) {
        setState(() => _filtersExtent = box.size.height);
      }
    });
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return Stack(
      children: [
        Positioned.fill(
          child: NotificationListener<ScrollNotification>(
            onNotification: _homeScrolled,
            child: scroller,
          ),
        ),
        Positioned(
          top: top,
          left: 0,
          right: 0,
          child: ExcludeSemantics(
            excluding: !_filtersShown,
            child: IgnorePointer(
              ignoring: !_filtersShown,
              child: AnimatedSlide(
                // Slides up behind the toolbar and fades out.
                offset: Offset(0, _filtersShown ? 0 : -1),
                duration: duration,
                curve: Curves.easeOut,
                child: KeyedSubtree(
                  key: _filtersKey,
                  child: Visibility(
                    visible: _filtersShown,
                    maintainState: true,
                    maintainAnimation: true,
                    maintainSize: true,
                    child: filters,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  bool _homeScrolled(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical ||
        notification is! ScrollUpdateNotification &&
            notification is! ScrollEndNotification) {
      return false;
    }
    final pixels = notification.metrics.pixels;
    final delta = notification is ScrollUpdateNotification
        ? notification.scrollDelta ?? 0
        : 0;
    final shown = pixels <= 1
        ? true
        : delta > 1 && pixels > _filtersExtent
        ? false
        : delta < -1
        ? true
        : _filtersShown;
    if (shown != _filtersShown) setState(() => _filtersShown = shown);
    return false;
  }
}
