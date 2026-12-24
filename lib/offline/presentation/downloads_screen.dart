import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/icons/inkora_icons.dart';
import '../../app/l10n/app_strings.dart';
import '../../app/scroll_cache.dart';
import '../../app/theme/inkora_theme.dart';
import '../../app/widgets/ink_bottom_bar.dart';
import '../../app/widgets/ink_filter_bar.dart';
import '../../app/widgets/ink_screen_header.dart';
import '../../app/widgets/inkora_shell.dart';
import '../../app/widgets/inkora_widgets.dart';
import '../../features/library/domain/catalogue.dart';
import '../../features/library/domain/catalogue_filters.dart';
import '../../features/library/domain/volume_progress.dart';
import '../../features/library/presentation/browse_floating_tools.dart';
import '../../features/library/presentation/catalogue_filters_sheet.dart';
import '../../features/library/presentation/catalogue_presentation.dart';
import '../../features/library/presentation/catalogue_toolbar.dart';
import '../../features/library/presentation/progress_format.dart';
import '../../features/library/presentation/volume_actions.dart';
import '../../features/library/presentation/volume_browser.dart';
import '../application/offline_coordinator.dart';
import '../data/download_store.dart';
import 'download_book_action.dart';
import 'download_queue_card.dart';
import 'download_status.dart';

/// Downloads shows transfer and offline book rows below one filter bar.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key, this.onRemoveDownload, this.seriesId});
  final Future<void> Function(String jobId)? onRemoveDownload;
  final String? seriesId;
  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _browser = VolumeBrowserController();
  late final _actions = VolumeActions(
    open: (volume) => openBookReader(context, volume.item),
    mark: _mark,
  );
  late CatalogueSort _sort = widget.seriesId == null
      ? CatalogueSort.title
      : CatalogueSort.sequence;
  String _term = '';
  Timer? _debounce;
  MetadataFilters _metadataFilters = const MetadataFilters();

  bool get _root => widget.seriesId == null;

  /// The Downloads destination inside the shell: Home's toolbar, with the
  /// title, filters and search at the top right. A series' volumes, or a page
  /// hosted without the bar, keep their outlined header and floating tools.
  bool _hosted(BuildContext context) =>
      _root && InkBottomBarScope.maybeOf(context) != null;

  /// Space above the first row: below the header, or a small gap without one.
  double _topInset(BuildContext bodyContext) => _hosted(bodyContext)
      ? InkSpace.sm
      : InkScreenHeader.bodyInset(bodyContext);

  Future<void> _mark(SeriesVolume volume, {required bool read}) async {
    try {
      await markVolumes(ref, [volume], read: read);
      if (mounted) {
        notifyInk(
          context,
          'Reading status updated: {0}',
          arguments: [AppStrings.of(context).quantity(1, 'volume')],
        );
      }
    } catch (_) {
      if (mounted) notifyInk(context, 'Unable to save reading progress.');
    }
  }

  /// Keystrokes never rebuild the screen (the field owns its clear button);
  /// the term changes once per 180-ms pause.
  void _searchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      final term = value.trim().toLowerCase();
      if (mounted && term != _term) _change(() => _term = term);
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    if (_term.isNotEmpty) _change(() => _term = '');
  }

  Iterable<DownloadedBook> _scopeBooks(List<DownloadedSeries> all) => _root
      ? all.expand((group) => group.books)
      : _seriesIn(all)?.books ?? const <DownloadedBook>[];

  DownloadedSeries? _seriesIn(List<DownloadedSeries> all) => all
      .where(
        (group) =>
            group.item.kind == CatalogueKind.series &&
            group.item.id == widget.seriesId,
      )
      .firstOrNull;

  static bool _matches(CatalogueItem item, MetadataFilters filters) =>
      filters.matches(item.metadata) &&
      (filters.readingStatus == ReadingStatus.any ||
          item.readingStatus == filters.readingStatus);

  Future<void> _filters() async {
    final all = ref.read(downloadedReadingSeriesProvider).asData?.value ?? [];
    final queue = _root ? _transferSummary().books : const <TransferBook>[];
    final pending = {for (final book in queue) book.bookId};
    final transfers = _matchingTransfers(queue).length;
    final items = [
      for (final book in _scopeBooks(all))
        if (!pending.contains(book.item.id)) book.item,
    ];
    final term = _term;
    final options = <CatalogueFacet, List<String>>{};
    for (final facet in CatalogueFacet.values) {
      final values =
          items
              .expand((item) => facet.entries(item.metadata))
              .where((value) => value.isNotEmpty)
              .toSet()
              .toList()
            ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      if (values.isNotEmpty) options[facet] = values;
    }
    var sort = _sort;
    final result = await showInkPopup<CatalogueFilterResult>(
      context: context,
      child: CatalogueFiltersSheet(
        options: Future.value(options),
        filters: _metadataFilters,
        showReadingFilters: true,
        offlineReading: true,
        catalogueRows: [
          StatefulBuilder(
            builder: (_, update) => InkSortButton<CatalogueSort>(
              key: const Key('downloads-sort'),
              row: true,
              value: sort,
              options: catalogueSortOptions(recent: false, sequence: !_root),
              onSelected: (value) => update(() => sort = value),
            ),
          ),
        ],
        // The loaded offline shelf is small and already in memory.
        count: (filters, _) async =>
            transfers +
            items
                .where(
                  (item) =>
                      item.title.toLowerCase().contains(term) &&
                      _matches(item, filters),
                )
                .length,
      ),
    );
    if (mounted && result != null) {
      _change(() {
        _metadataFilters = result.filters;
        _sort = sort;
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    _browser.dispose();
    super.dispose();
  }

  void _change(VoidCallback change) {
    setState(change);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  QueueSummary _transferSummary() =>
      QueueSummary.of(ref.read(downloadsProvider).asData?.value ?? const []);

  Iterable<TransferBook> _matchingTransfers(List<TransferBook> books) =>
      books.where((book) => book.title.toLowerCase().contains(_term));

  @override
  Widget build(BuildContext context) {
    final series = ref.watch(downloadedReadingSeriesProvider);
    final queue = _root
        ? ref.watch(
            downloadsProvider.select(
              (value) => QueueSummary.of(value.asData?.value ?? const []),
            ),
          )
        : const QueueSummary([]);
    final queueError =
        _root && ref.watch(downloadsProvider.select((value) => value.hasError));

    final hosted = _hosted(context);
    final page = Scaffold(
      extendBodyBehindAppBar: !hosted,
      floatingActionButton: hosted
          ? null
          : BrowseFloatingTools(
              filtersKey: const Key('downloads-filters'),
              onFilters: _filters,
              filtersActive: !_metadataFilters.isEmpty,
            ),
      appBar: hosted
          ? AppBar(
              key: const Key('downloads-header'),
              scrolledUnderElevation: 0,
              automaticallyImplyLeading: false,
              // A bar destination needs no Back; a series' downloads keep it.
              leading: _root
                  ? null
                  : BackButton(
                      key: const Key('downloads-back'),
                      onPressed: () =>
                          context.canPop() ? context.pop() : context.go('/'),
                    ),
              title: const InkToolbarTitle(LText('Offline')),
              actions: [
                IconButton(
                  key: const Key('downloads-filters'),
                  tooltip: context.tr('Filters'),
                  icon: Badge(
                    isLabelVisible: !_metadataFilters.isEmpty,
                    child: const Icon(InkIcons.slidersHorizontal),
                  ),
                  onPressed: _filters,
                ),
                InkHeaderSearch(
                  key: const Key('downloads-search'),
                  controller: _search,
                  hint: 'Search',
                  centered: true,
                  resultsBuilder: (context) => series.maybeWhen(
                    data: (all) => _searchResults(context, all, queue.books),
                    orElse: () => const SizedBox.shrink(),
                  ),
                  onChanged: _searchChanged,
                  onClear: _clearSearch,
                ),
              ],
            )
          : InkScreenHeader(
              fadeBehind: true,
              title: LText(_root ? 'Downloads' : 'Downloaded volumes'),
              actions: [
                InkHeaderSearch(
                  key: const Key('downloads-search'),
                  controller: _search,
                  hint: _root ? 'Search' : 'Search downloaded volumes',
                  onChanged: _searchChanged,
                  onClear: _clearSearch,
                ),
              ],
            ),
      body: Builder(
        // Read the inset below the Scaffold, which reports the header height.
        builder: (bodyContext) {
          final body = SafeArea(
            top: false,
            bottom: false,
            child: InkContent(
              child: series.when(
                loading: () => SingleChildScrollView(
                  padding: EdgeInsets.only(top: _topInset(bodyContext)),
                  child: const InkSkeletonList(key: Key('downloads-skeleton')),
                ),
                error: (_, _) => Padding(
                  padding: EdgeInsets.only(top: _topInset(bodyContext)),
                  child: InkEmptyState(
                    icon: InkIcons.warningCircle,
                    title: 'Offline shelf unavailable',
                    message: 'Unable to open your downloaded books.',
                    label: 'Retry',
                    action: () {
                      ref.invalidate(offlineCoordinatorProvider);
                      ref.invalidate(downloadedReadingSeriesProvider);
                    },
                  ),
                ),
                data: (all) =>
                    _content(bodyContext, all, queue.books, queueError),
              ),
            ),
          );
          return body;
        },
      ),
    );
    // The toolbar slides with the page between bottom bar destinations.
    return hosted ? InkoraShell.destinationBody(context, page) : page;
  }

  /// The rows matching the search, filters and sort: running transfers, then
  /// finished volumes. Shared by the page and the search card.
  ({List<TransferBook> transfers, List<DownloadedBook> volumes}) _filtered(
    List<DownloadedSeries> all,
    List<TransferBook> queue,
  ) {
    final root = _root;
    final parent = root ? null : _seriesIn(all);
    final scoped = root
        ? _scopeBooks(all)
        : parent?.books ?? const <DownloadedBook>[];
    final transfers = _matchingTransfers(queue).toList();
    final pending = {for (final book in queue) book.bookId};
    final volumes = [
      for (final book in scoped)
        if (!pending.contains(book.item.id) &&
            book.item.title.toLowerCase().contains(_term) &&
            _matches(book.item, _metadataFilters))
          book,
    ];
    final titles = <String, String>{};
    String folded(String title) => titles.putIfAbsent(title, title.toLowerCase);
    int compare(String a, String b) => _sort == CatalogueSort.titleDescending
        ? folded(b).compareTo(folded(a))
        : folded(a).compareTo(folded(b));
    if (_sort != CatalogueSort.sequence) {
      transfers.sort((a, b) => compare(a.title, b.title));
      volumes.sort((a, b) => compare(a.item.title, b.item.title));
    }
    return (transfers: transfers, volumes: volumes);
  }

  /// Matches listed inside the search card of the hosted Downloads.
  Widget _searchResults(
    BuildContext context,
    List<DownloadedSeries> all,
    List<TransferBook> queue,
  ) {
    final (:transfers, :volumes) = _filtered(all, queue);
    final count = transfers.length + volumes.length;
    if (count == 0) {
      return const Padding(
        padding: EdgeInsets.all(InkSpace.xl),
        child: Center(
          child: LText('No matching books', key: Key('search-no-results')),
        ),
      );
    }
    return InkSearchResults(
      label: AppStrings.of(context).quantity(count, 'book'),
      itemCount: count,
      itemBuilder: (_, index) {
        if (index < transfers.length) {
          final transfer = transfers[index];
          return DownloadTransferRow(
            key: ValueKey('search-transfer-${transfer.id}'),
            id: transfer.id,
          );
        }
        return _completedRow(context, volumes[index - transfers.length]);
      },
    );
  }

  Widget _content(
    BuildContext context,
    List<DownloadedSeries> all,
    List<TransferBook> queue,
    bool queueError,
  ) {
    final root = _root;
    final parent = root ? null : _seriesIn(all);
    final (:transfers, :volumes) = _filtered(all, queue);
    final count = transfers.length + volumes.length;
    final empty =
        queue.isEmpty && (root ? all.isEmpty : (parent?.books.isEmpty ?? true));
    final keys = <Key, int>{
      for (final (index, book) in transfers.indexed)
        ValueKey('download-transfer-${book.id}'): index,
      for (final (index, book) in volumes.indexed)
        ValueKey('download-row-${book.item.identity}'):
            transfers.length + index,
    };

    return CustomScrollView(
      controller: _scroll,
      scrollCacheExtent: cacheOneViewport,
      slivers: [
        SliverToBoxAdapter(child: SizedBox(height: _topInset(context))),
        if (count > 0)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                InkSpace.lg,
                InkSpace.sm,
                InkSpace.lg,
                InkSpace.xs,
              ),
              child: Text(
                AppStrings.of(context).quantity(count, 'book'),
                textAlign: TextAlign.start,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        if (queueError)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(InkSpace.lg),
              child: LText('Unable to load download jobs.'),
            ),
          ),
        if (count == 0)
          // Centred in the space under the toolbar, as on History.
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: InkEmptyState(
                icon: InkIcons.downloadSimple,
                title: empty
                    ? 'Your offline shelf is empty'
                    : 'No matching books',
                message: empty
                    ? 'Download a volume using the button beside its name.'
                    : 'Try another title.',
                label: empty ? 'Browse libraries' : null,
                action: empty ? () => context.go('/libraries') : null,
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: InkSpace.lg),
            sliver: SliverList.builder(
              key: const Key('downloads-list'),
              itemCount: count,
              findChildIndexCallback: root ? (key) => keys[key] : null,
              itemBuilder: (_, index) {
                if (index < transfers.length) {
                  final transfer = transfers[index];
                  return DownloadTransferRow(
                    key: ValueKey('download-transfer-${transfer.id}'),
                    id: transfer.id,
                  );
                }
                final book = volumes[index - transfers.length];
                if (root) {
                  return _completedRow(context, book);
                }
                return VolumeRow(
                  key: ValueKey('download-volume-${book.item.id}'),
                  seriesId: widget.seriesId!,
                  volume: downloadedVolume(book, widget.seriesId!),
                  index: index,
                  current: false,
                  selecting: false,
                  controller: _browser,
                  actions: _actions,
                  onRemoveDownload: widget.onRemoveDownload,
                  showCompletedDownload: true,
                );
              },
            ),
          ),
        if (count > 0)
          SliverToBoxAdapter(
            child: BrowseToolsClearance(hosted: _hosted(context)),
          ),
      ],
    );
  }

  Widget _completedRow(BuildContext context, DownloadedBook book) {
    final item = book.item;
    final strings = AppStrings.of(context);
    final ready = strings.text('Ready offline');
    final status = [
      if (item.isEbook)
        facetValueLabel(
          context,
          CatalogueFacet.mediaType,
          item.metadata.mediaType,
        )
      else if (item.pageCount > 0)
        strings.quantity(item.pageCount, 'page'),
      formatBytes(strings, book.bytes),
      formatItemProgress(strings, item).label,
    ].reduce((a, b) => strings.text('{0} · {1}', [a, b]));
    return DownloadListRow(
      key: ValueKey('download-row-${item.identity}'),
      item: item,
      status: strings.text('{0} · {1}', [ready, status]),
      ratio: 1,
      onOpen: () => openBookReader(context, item),
      onRemove: () => _removeCompleted(context, book),
      actions: [
        DownloadBookAction(
          bookId: item.id,
          title: item.title,
          completedJob: book.job,
          onRemoveDownload: widget.onRemoveDownload,
        ),
      ],
    );
  }

  Future<void> _removeCompleted(
    BuildContext context,
    DownloadedBook book,
  ) async {
    if (!await confirmRemoveDownload(context, book.item.title) ||
        !context.mounted) {
      return;
    }
    try {
      await removeBookDownload(
        ref,
        book.item.id,
        job: book.job,
        onRemoveDownload: widget.onRemoveDownload,
      );
    } catch (_) {
      if (context.mounted) {
        notifyInk(context, 'Unable to remove this download. Try again.');
      }
    }
  }
}

/// A downloaded book as a series volume row input.
SeriesVolume downloadedVolume(DownloadedBook book, String seriesId) =>
    SeriesVolume(
      id: book.item.id,
      seriesId: book.item.seriesId ?? seriesId,
      title: book.item.title,
      libraryId: book.item.libraryId,
      number: book.item.number,
      pageCount: book.item.pageCount,
      modified: book.item.modified,
      mediaType: book.item.metadata.mediaType,
      serverStatus: book.item.readingStatus,
    );
