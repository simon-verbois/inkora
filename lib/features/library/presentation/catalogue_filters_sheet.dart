import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_dialogs.dart';
import '../../../app/widgets/ink_filter_bar.dart';
import '../../../app/widgets/ink_filter_group.dart';
import '../../../app/widgets/ink_snap_sheet.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../domain/catalogue_filters.dart';
import 'catalogue_detail_widgets.dart'
    show humanizeMetadata, catalogueFormatLabel;
import 'progress_format.dart';

typedef CatalogueFilterResult = ({
  bool showUnavailable,
  MetadataFilters filters,
});

/// Result count of a filter draft (catalogue: one indexed SQL COUNT;
/// Downloads: an in-memory match over the loaded shelf).
typedef CatalogueFilterCount = Future<int> Function(
  MetadataFilters filters,
  bool showUnavailable,
);

/// Display order of the advanced filter sections.
const _facetOrder = [
  CatalogueFacet.mediaType,
  CatalogueFacet.status,
  CatalogueFacet.genres,
  CatalogueFacet.tags,
  CatalogueFacet.authors,
  CatalogueFacet.publisher,
  CatalogueFacet.language,
  CatalogueFacet.ageRating,
];

String _sectionLabel(CatalogueFacet facet) => switch (facet) {
  CatalogueFacet.status => 'Publication status',
  _ => facet.label,
};

/// Short format names for server MIME types; other server values unchanged.
String facetValueLabel(
  BuildContext context,
  CatalogueFacet facet,
  String value,
) => switch (facet) {
  CatalogueFacet.mediaType => catalogueFormatLabel(value),
  CatalogueFacet.status => context.tr(humanizeMetadata(value)),
  _ => value,
};

/// Advanced metadata filters as chips (one value per dimension). Reading
/// status and Downloaded pass through unchanged unless [showReadingFilters]
/// exposes them in the draft when Home uses popup-only controls.
/// The footer shows the draft's result count, queried once per settled change
/// ([countDelay]); stale answers are ignored.
class CatalogueFiltersSheet extends StatefulWidget {
  const CatalogueFiltersSheet({
    super.key,
    required this.options,
    required this.filters,
    this.showUnavailable,
    this.showReadingFilters = false,
    this.offlineReading = false,
    this.count,
    this.catalogueRows = const [],
  });
  final Future<CatalogueFacets> options;
  final MetadataFilters filters;
  final bool showReadingFilters;

  /// Downloads: every entry is already offline, so Downloaded is omitted.
  final bool offlineReading;

  /// Rows of the settings block above the filters (library, sort, saved
  /// searches), as [InkFilterRow]s.
  final List<Widget> catalogueRows;

  /// Null hides the unavailable-items switch (Downloads).
  final bool? showUnavailable;
  final CatalogueFilterCount? count;

  static const countDelay = Duration(milliseconds: 250);

  @override
  State<CatalogueFiltersSheet> createState() => _CatalogueFiltersSheetState();
}

class _CatalogueFiltersSheetState extends State<CatalogueFiltersSheet> {
  late ReadingStatus _readingStatus = widget.filters.readingStatus;
  late bool _downloadedOnly = widget.filters.downloadedOnly;
  late bool _unavailable = widget.showUnavailable ?? false;
  late final _selected = Map<CatalogueFacet, String>.of(widget.filters.values);
  Timer? _countTimer;
  int _countRequest = 0;
  int? _count;

  MetadataFilters get _draft => MetadataFilters.from(
    _selected,
    readingStatus: _readingStatus,
    downloadedOnly: _downloadedOnly,
  );

  @override
  void initState() {
    super.initState();
    _scheduleCount(immediate: true);
  }

  @override
  void dispose() {
    _countTimer?.cancel();
    super.dispose();
  }

  void _scheduleCount({bool immediate = false}) {
    final count = widget.count;
    if (count == null) return;
    _countTimer?.cancel();
    final request = ++_countRequest;
    void run() {
      count(_draft, _unavailable).then(
        (value) {
          if (mounted && request == _countRequest) {
            setState(() => _count = value);
          }
        },
        onError: (Object _) {
          if (mounted && request == _countRequest) {
            setState(() => _count = null);
          }
        },
      );
    }

    if (immediate) {
      run();
    } else {
      _countTimer = Timer(CatalogueFiltersSheet.countDelay, run);
    }
  }

  void _update(VoidCallback change) {
    setState(change);
    _scheduleCount();
  }

  void _select(CatalogueFacet facet, String? value) => _update(() {
    if (value == null) {
      _selected.remove(facet);
    } else {
      _selected[facet] = value;
    }
  });

  void _reset() => _update(() {
    _readingStatus = ReadingStatus.any;
    _downloadedOnly = false;
    _selected.clear();
  });

  /// Chips of the filters in force, each removable on its own.
  Widget _activeFilters(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chips = <Widget>[
      if (widget.showReadingFilters && _readingStatus != ReadingStatus.any)
        _activeChip(
          context,
          const ValueKey('active-reading'),
          context.tr(readingStatusLabel(_readingStatus)),
          () => _update(() => _readingStatus = ReadingStatus.any),
        ),
      if (widget.showReadingFilters && _downloadedOnly)
        _activeChip(
          context,
          const ValueKey('active-downloaded'),
          context.tr('Downloaded'),
          () => _update(() => _downloadedOnly = false),
        ),
      for (final entry in _selected.entries)
        _activeChip(
          context,
          ValueKey('active-${entry.key.name}'),
          facetValueLabel(context, entry.key, entry.value),
          () => _select(entry.key, null),
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: InkSpace.md),
      child: Wrap(
        key: const Key('filters-active'),
        spacing: InkSpace.xs + 2,
        runSpacing: InkSpace.xs,
        children: [
          for (final chip in chips)
            Theme(
              data: Theme.of(context).copyWith(
                chipTheme: ChipTheme.of(context).copyWith(
                  backgroundColor: scheme.primary,
                  labelStyle: TextStyle(color: scheme.onPrimary),
                  deleteIconColor: scheme.onPrimary,
                ),
              ),
              child: chip,
            ),
        ],
      ),
    );
  }

  Widget _activeChip(
    BuildContext context,
    Key key,
    String label,
    VoidCallback onRemove,
  ) => InputChip(
    key: key,
    label: Text(label),
    onDeleted: onRemove,
    deleteButtonTooltipMessage: context.tr('Clear'),
  );

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final downloadedRow = widget.showReadingFilters && !widget.offlineReading;
    final rows = [
      ...widget.catalogueRows,
      if (downloadedRow)
        InkFilterRow(
          key: const ValueKey('reading-filter-downloaded'),
          icon: InkIcons.downloadSimple,
          title: 'Downloaded',
          onTap: () => _update(() => _downloadedOnly = !_downloadedOnly),
          trailing: ExcludeSemantics(
            child: IgnorePointer(
              child: Switch(value: _downloadedOnly, onChanged: (_) {}),
            ),
          ),
        ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkSheetHeader(
          title: 'Filters',
          action: _draft.isEmpty
              ? null
              : Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    key: const Key('filters-reset'),
                    onPressed: _reset,
                    child: const LText('Reset'),
                  ),
                ),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: InkSheetViewport.scrollControllerOf(context),
            physics: InkSheetViewport.isResizableOf(context)
                ? const AlwaysScrollableScrollPhysics()
                : null,
            padding: const EdgeInsets.symmetric(horizontal: InkSpace.lg),
            // Flat chips: a tonal fill and no outline, accent when chosen.
            child: Theme(
              data: theme.copyWith(
                chipTheme: theme.chipTheme.copyWith(
                  side: BorderSide.none,
                  backgroundColor: scheme.surfaceContainerHigh,
                  selectedColor: scheme.primaryContainer,
                ),
              ),
              child: FutureBuilder<CatalogueFacets>(
                future: widget.options,
                builder: (context, snapshot) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _activeFilters(context),
                    if (widget.showReadingFilters)
                      Padding(
                        padding: const EdgeInsets.only(bottom: InkSpace.md),
                        child: _StatusSegments(
                          key: const Key('reading-filter-choices'),
                          value: _readingStatus,
                          onChanged: (value) =>
                              _update(() => _readingStatus = value),
                        ),
                      ),
                    if (rows.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: InkSpace.sm),
                        child: InkFilterGroup(children: rows),
                      ),
                    if (snapshot.hasError)
                      const LText('Saved catalogue unavailable.')
                    else if (!snapshot.hasData)
                      const LinearProgressIndicator()
                    else
                      for (final facet in _facetOrder)
                        if (snapshot.data![facet]?.isNotEmpty == true ||
                            _selected.containsKey(facet))
                          _FacetSection(
                            key: ValueKey('filter-section-${facet.name}'),
                            facet: facet,
                            values: snapshot.data![facet] ?? const [],
                            selected: _selected[facet],
                            onSelected: (value) => _select(facet, value),
                          ),
                    if (widget.showUnavailable != null)
                      SwitchListTile(
                        key: const Key('filters-unavailable'),
                        contentPadding: EdgeInsets.zero,
                        title: const LText('Show unavailable items'),
                        subtitle: const LText(
                          'Keep removed titles and historical list entries visible.',
                        ),
                        value: _unavailable,
                        onChanged: (value) =>
                            _update(() => _unavailable = value),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            InkSpace.lg,
            InkSpace.sm,
            InkSpace.lg,
            InkSpace.lg,
          ),
          child: FilledButton(
            key: const Key('filters-apply'),
            onPressed: () => Navigator.pop(context, (
              showUnavailable: _unavailable,
              filters: _draft,
            )),
            child: Text(
              _count == null
                  ? strings.text('Show results')
                  : strings.text('Show results ({0})', [_count]),
              key: const Key('filters-result-count'),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }
}

/// Reading status as one row of equal segments (All, Unread, In progress,
/// Completed). A long localized label wraps inside its segment.
class _StatusSegments extends StatelessWidget {
  const _StatusSegments({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final ReadingStatus value;
  final ValueChanged<ReadingStatus> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: scheme.surfaceContainerHigh,
        shape: const RoundedRectangleBorder(borderRadius: InkRadius.large),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final status in ReadingStatus.values)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: value == status,
                    label: context.tr(readingStatusLabel(status)),
                    onTap: () => onChanged(status),
                    excludeSemantics: true,
                    child: Material(
                      key: ValueKey('reading-filter-${status.name}'),
                      color: value == status
                          ? scheme.primary
                          : Colors.transparent,
                      shape: const RoundedRectangleBorder(
                        borderRadius: InkRadius.medium,
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => onChanged(status),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: InkoraLayout.touchTargetOf(context),
                          ),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: InkSpace.xs,
                                vertical: InkSpace.sm,
                              ),
                              child: LText(
                                readingStatusLabel(status),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: value == status
                                      ? scheme.onPrimary
                                      : scheme.onSurfaceVariant,
                                  fontWeight: value == status
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One dimension's chips. A short list shows every value; a long one shows
/// the first few (the chosen value always among them) and a "See all" button
/// opening a searchable list.
class _FacetSection extends StatelessWidget {
  const _FacetSection({
    super.key,
    required this.facet,
    required this.values,
    required this.selected,
    required this.onSelected,
  });
  final CatalogueFacet facet;
  final List<String> values;
  final String? selected;
  final ValueChanged<String?> onSelected;

  /// Lists up to [inline] + 2 values stay fully inline.
  static const inline = 6;

  Future<void> _openAll(BuildContext context, List<String> all) async {
    final picked = await showInkPopup<_Pick>(
      context: context,
      heightFactor: .85,
      child: _FacetPicker(facet: facet, values: all, selected: selected),
    );
    if (picked != null) onSelected(picked.value);
  }

  @override
  Widget build(BuildContext context) {
    final all = {...values, ?selected}.toList();
    final collapsed = all.length > inline + 2;
    final shown = collapsed ? all.take(inline).toList() : all;
    if (selected != null && !shown.contains(selected)) {
      shown.insert(0, selected!);
    }
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: InkSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: LText(
              _sectionLabel(facet),
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: InkSpace.sm),
          Wrap(
            spacing: InkSpace.xs + 2,
            runSpacing: InkSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final value in shown)
                InkFilterChip(
                  key: ValueKey('filter-${facet.name}-$value'),
                  label: facetValueLabel(context, facet, value),
                  translate: false,
                  selected: value == selected,
                  onSelected: () =>
                      onSelected(value == selected ? null : value),
                ),
              if (collapsed)
                TextButton(
                  key: ValueKey('filter-more-${facet.name}'),
                  onPressed: () => _openAll(context, all),
                  child: Text(context.tr('See all ({0})', [all.length])),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The value picked in [_FacetPicker]; null [value] clears the dimension.
class _Pick {
  const _Pick(this.value);
  final String? value;
}

/// Every value of a long dimension in a searchable list. One value per
/// dimension: choosing the current one clears it.
class _FacetPicker extends StatefulWidget {
  const _FacetPicker({
    required this.facet,
    required this.values,
    required this.selected,
  });
  final CatalogueFacet facet;
  final List<String> values;
  final String? selected;

  @override
  State<_FacetPicker> createState() => _FacetPickerState();
}

class _FacetPickerState extends State<_FacetPicker> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.toLowerCase();
    final matches = [
      for (final value in widget.values)
        if (query.isEmpty ||
            facetValueLabel(
              context,
              widget.facet,
              value,
            ).toLowerCase().contains(query))
          value,
    ];
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkSheetHeader(
          title: _sectionLabel(widget.facet),
          action: widget.selected == null
              ? null
              : Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    key: const Key('filter-picker-clear'),
                    onPressed: () => Navigator.pop(context, const _Pick(null)),
                    child: const LText('Clear'),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            InkSpace.lg,
            0,
            InkSpace.lg,
            InkSpace.sm,
          ),
          child: TextField(
            key: ValueKey('filter-search-${widget.facet.name}'),
            controller: _search,
            decoration: InputDecoration(
              isDense: true,
              hintText: context.tr('Search'),
              prefixIcon: const Icon(InkIcons.magnifyingGlass, size: 18),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 40,
                minHeight: 40,
              ),
            ),
            onChanged: (value) => setState(() => _query = value.trim()),
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: InkSheetViewport.scrollControllerOf(context),
            padding: const EdgeInsets.only(bottom: InkSpace.lg),
            itemCount: matches.length,
            itemBuilder: (context, index) {
              final value = matches[index];
              final chosen = value == widget.selected;
              return ListTile(
                key: ValueKey('filter-${widget.facet.name}-$value'),
                selected: chosen,
                selectedColor: scheme.primary,
                title: Text(facetValueLabel(context, widget.facet, value)),
                trailing: chosen ? const Icon(InkIcons.check, size: 20) : null,
                onTap: () =>
                    Navigator.pop(context, _Pick(chosen ? null : value)),
              );
            },
          ),
        ),
      ],
    );
  }
}
