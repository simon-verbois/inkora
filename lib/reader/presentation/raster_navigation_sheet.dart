import 'package:material_ui/material_ui.dart';

import '../../app/icons/inkora_icons.dart';
import '../../app/l10n/app_strings.dart';
import '../../app/scroll_cache.dart';
import '../../app/theme/inkora_motion.dart';
import '../../app/theme/inkora_theme.dart';
import '../../app/widgets/inkora_widgets.dart';
import '../../features/library/presentation/progress_format.dart';
import '../data/raster_bookmarks.dart';
import '../data/reader_repository.dart';
import '../domain/reader_manifest.dart';
import 'reader_page_image.dart';

/// Only mounted grid cells acquire pages; leaving cancels their requests.
class RasterNavigationSheet extends StatefulWidget {
  const RasterNavigationSheet({
    super.key,
    required this.reader,
    required this.bookmarks,
    required this.current,
    this.showBookmarks = false,
  });
  final OpenReader reader;
  final RasterBookmarks bookmarks;
  final ReaderLocator current;
  final bool showBookmarks;
  @override
  State<RasterNavigationSheet> createState() => _RasterNavigationSheetState();
}

class _RasterNavigationSheetState extends State<RasterNavigationSheet> {
  late Future<List<RasterBookmark>> _values = widget.bookmarks.read();
  late bool _bookmarks = widget.showBookmarks;
  bool _busy = false;
  ScrollController? _grid;

  /// Thumbnails per row for [width]: wide enough to read a page, never fewer
  /// than three so a phone shows about nine at once.
  static int _columns(double width) => (width / 124).floor().clamp(3, 8);
  static const _gap = 10.0;
  static const _labelHeight = 22.0;

  /// Row geometry for one layout width. The grid opens on the row of the
  /// current page, so the controller starts there and the first frame never
  /// builds (and fetches) the top of the book only to scroll away.
  ({int columns, double tileWidth, double rowExtent}) _geometry(
    double width,
    double scale,
  ) {
    final columns = _columns(width);
    final tileWidth = (width - _gap * (columns - 1)) / columns;
    return (
      columns: columns,
      tileWidth: tileWidth,
      rowExtent: tileWidth * 1.5 + _labelHeight * scale,
    );
  }

  ScrollController _controller(double width, double scale) {
    if (_grid != null) return _grid!;
    final geometry = _geometry(width, scale);
    final row = widget.current.pageIndex ~/ geometry.columns;
    return _grid = ScrollController(
      initialScrollOffset: row * (geometry.rowExtent + _gap),
    );
  }

  @override
  void dispose() {
    _grid?.dispose();
    super.dispose();
  }

  String? _error;
  Future<void> _add() async {
    setState(() => _busy = true);
    final result = await showDialog<String>(
      context: context,
      animationStyle: InkoraMotion.fastStyle(context),
      builder: (_) => const _BookmarkNoteDialog(),
    );
    if (mounted) setState(() => _busy = false);
    if (result == null || !mounted) return;
    await _mutate(
      () => widget.bookmarks.add(
        RasterBookmark(
          widget.reader.manifest.revision,
          widget.current.pageIndex,
          widget.current.fraction,
          result,
        ),
      ),
    );
  }

  Future<void> _mutate(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) {
        setState(() {
          _values = widget.bookmarks.read();
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to save bookmarks.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          InkSpace.lg,
          0,
          InkSpace.lg,
          InkSpace.lg,
        ),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: LText(
                    'Page overview',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const CloseButton(),
              ],
            ),
            const SizedBox(height: InkSpace.sm),
            Row(
              children: [
                Expanded(
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: false,
                        label: Text(context.tr('Pages')),
                      ),
                      ButtonSegment(
                        value: true,
                        label: Text(context.tr('Bookmarks')),
                      ),
                    ],
                    selected: {_bookmarks},
                    onSelectionChanged: (value) =>
                        setState(() => _bookmarks = value.first),
                  ),
                ),
                const SizedBox(width: InkSpace.sm),
                IconButton.filledTonal(
                  tooltip: context.tr('Add bookmark'),
                  onPressed: _busy ? null : _add,
                  icon: const Icon(InkIcons.bookmarks),
                ),
              ],
            ),
            const SizedBox(height: InkSpace.md),
            if (_error != null) LText(_error!),
            Expanded(child: _bookmarks ? _bookmarkList() : _pageGrid()),
          ],
        ),
      ),
    ),
  );

  Widget _bookmarkList() => FutureBuilder<List<RasterBookmark>>(
    future: _values,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const SingleChildScrollView(
          child: InkEmptyState(
            icon: InkIcons.warningCircle,
            title: 'Unable to load bookmarks.',
          ),
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.data!.isEmpty) {
        return const SingleChildScrollView(
          child: InkEmptyState(
            icon: InkIcons.bookmarks,
            title: 'No bookmarks yet.',
          ),
        );
      }
      return ListView.builder(
        itemCount: snapshot.data!.length,
        itemBuilder: (context, index) {
          final bookmark = snapshot.data![index];
          final valid =
              bookmark.revision == widget.reader.manifest.revision &&
              bookmark.page < widget.reader.manifest.pages.length;
          return ListTile(
            title: Text(
              pagePositionLabel(
                AppStrings.of(context),
                bookmark.page,
                widget.reader.manifest.pages.length,
              ),
            ),
            subtitle: valid
                ? (bookmark.note.isEmpty ? null : Text(bookmark.note))
                : const LText(
                    'This bookmark belongs to an older book revision.',
                  ),
            onTap: !valid
                ? null
                : () => Navigator.pop(context, bookmark.locator),
            trailing: IconButton(
              tooltip: context.tr('Remove bookmark'),
              onPressed: _busy
                  ? null
                  : () => _mutate(() => widget.bookmarks.remove(bookmark)),
              icon: const Icon(InkIcons.trash),
            ),
          );
        },
      );
    },
  );

  /// Thumbnails are cheap (a quarter-megabyte decode each) and fetched by the
  /// cells that are mounted, so mounting one viewport ahead and behind keeps
  /// them ready before a flick reaches them, and leaving cancels the rest.
  Widget _pageGrid() => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final geometry = _geometry(constraints.maxWidth, scale);
      final colors = Theme.of(context).colorScheme;
      final strings = AppStrings.of(context);
      final pages = widget.reader.manifest.pages.length;
      return GridView.builder(
        controller: _controller(constraints.maxWidth, scale),
        scrollCacheExtent: cacheOneViewport,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: geometry.columns,
          mainAxisExtent: geometry.rowExtent,
          crossAxisSpacing: _gap,
          mainAxisSpacing: _gap,
        ),
        itemCount: pages,
        itemBuilder: (context, index) {
          final selected = index == widget.current.pageIndex;
          return Semantics(
            selected: selected,
            label: pagePositionLabel(strings, index, pages),
            excludeSemantics: true,
            button: true,
            child: InkWell(
              key: Key('page-tile-$index'),
              borderRadius: InkRadius.small,
              onTap: () => Navigator.pop(context, ReaderLocator(index)),
              child: Column(
                children: [
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest,
                        borderRadius: InkRadius.small,
                        border: Border.all(
                          color: selected ? colors.primary : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: InkRadius.small,
                        child: ReaderPageImage(
                          manifest: widget.reader.manifest,
                          index: index,
                          source: widget.reader.source,
                          visible: false,
                          decodeBudget: 256 * 1024,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: _labelHeight * scale,
                    child: Center(
                      child: Text(
                        '${index + 1}',
                        maxLines: 1,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: selected
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                              fontWeight: selected ? FontWeight.w700 : null,
                            ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class _BookmarkNoteDialog extends StatefulWidget {
  const _BookmarkNoteDialog();
  @override
  State<_BookmarkNoteDialog> createState() => _BookmarkNoteDialogState();
}

class _BookmarkNoteDialogState extends State<_BookmarkNoteDialog> {
  final _note = TextEditingController();
  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InkDialog(
    title: 'Add bookmark',
    content: TextField(
      controller: _note,
      maxLength: 500,
      decoration: InputDecoration(labelText: context.tr('Note (optional)')),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const LText('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _note.text.trim()),
        child: const LText('Save'),
      ),
    ],
  );
}
