import 'package:material_ui/material_ui.dart';

import '../../../app/scroll_cache.dart';
import '../../data/reader_repository.dart';
import '../../domain/reader_manifest.dart';
import '../../domain/reader_trace.dart';
import '../../domain/reading_settings.dart';
import '../../domain/webtoon_layout.dart';
import '../reader_page_image.dart';
import '../webtoon_scroll_physics.dart';
import 'edge_drag.dart';

/// Continuous vertical strip reader.
class WebtoonViewport extends StatefulWidget {
  const WebtoonViewport({
    required this.active,
    required this.reader,
    required this.settings,
    required this.locator,
    required this.onPosition,
    this.onStart,
    this.onEnd,
    super.key,
  });
  final bool active;
  final OpenReader reader;
  final ReadingSettings settings;
  final ReaderLocator locator;
  final ValueChanged<ReaderLocator> onPosition;

  /// Called after a deliberate drag past the top or bottom of the strip.
  final VoidCallback? onStart, onEnd;
  @override
  State<WebtoonViewport> createState() => _WebtoonViewportState();
}

class _WebtoonViewportState extends State<WebtoonViewport> {
  ScrollController? _controller;
  WebtoonLayout? _layout;
  double _viewportHeight = 0;
  bool _restoring = false;
  ({int first, int last})? _visibleRange;
  ({int first, int last})? _preparedRange;
  double _cacheExtent = 0;
  ReaderLocator? _lastReported;
  late final _edge = EdgeDrag(
    enabled: () => true,
    atStart: () => true,
    atEnd: () => true,
    onStart: () => widget.onStart?.call(),
    onEnd: () => widget.onEnd?.call(),
  );
  ({int page, int visible, double offset, WebtoonLayout layout})? _planned;
  void _scroll() {
    if (_restoring || !mounted || !widget.active || !_controller!.hasClients) {
      return;
    }
    final offset = _controller!.offset;
    ReaderTrace.sink?.call('scroll', null, {
      'offset': offset,
      'cacheExtent': _cacheExtent,
      'viewport': _viewportHeight,
      'velocity': widget.reader.prefetch?.policy.pixelsPerSecond,
    });
    final locator = _layout!.locate(offset);
    // Rebuilds and replans re-run this; an unchanged position is not a move
    // and must not re-arm the parent's save timer.
    final last = _lastReported;
    if (last == null ||
        last.pageIndex != locator.pageIndex ||
        last.fraction != locator.fraction ||
        last.documentLocator != locator.documentLocator) {
      _lastReported = locator;
      widget.onPosition(locator);
    }
    final visiblePages = _layout!.visible(offset, _viewportHeight);
    final visible = visiblePages.length;
    final range = (first: visiblePages.first, last: visiblePages.last);
    // Replanning allocates demand lists and sweeps work; per-pixel scroll
    // events only replan on page/visibility changes or ~1/8 viewport motion
    // (still fine-grained enough for velocity and reversal detection).
    final planned = _planned;
    if (planned == null ||
        !identical(planned.layout, _layout) ||
        planned.page != locator.pageIndex ||
        planned.visible != visible ||
        (planned.offset - offset).abs() >= _viewportHeight / 8) {
      _planned = (
        page: locator.pageIndex,
        visible: visible,
        offset: offset,
        layout: _layout!,
      );
      widget.reader.prefetch?.suspend(false);
      widget.reader.prefetch?.update(
        locator.pageIndex,
        layout: _layout,
        offset: offset,
        viewportHeight: _viewportHeight,
        visiblePages: visible,
      );
    }
    final prepared = _layout!.prepared(offset, _viewportHeight, _cacheExtent);
    final preparedRange = (first: prepared.first, last: prepared.last);
    // A newly intersecting prepared strip can change the memory allowance.
    // Refit at that boundary, before layout mounts it, rather than per pixel.
    if (range != _visibleRange || preparedRange != _preparedRange) {
      setState(() => _visibleRange = range);
    }
  }

  @override
  void didUpdateWidget(WebtoonViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(widget.locator, _lastReported)) return;
    if (_layout != null &&
        _controller!.hasClients &&
        (_layout!.offsetFor(widget.locator) - _controller!.offset).abs() > 1) {
      _restoring = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controller!.hasClients) return;
        _controller!.jumpTo(
          _layout!
              .offsetFor(widget.locator)
              .clamp(0.0, _controller!.position.maxScrollExtent),
        );
        _restoring = false;
        _scroll();
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      _viewportHeight = constraints.maxHeight;
      final readingWidth = WebtoonLayout.readingWidth(
        constraints.maxWidth,
        constraints.maxHeight,
        fullWidth: widget.settings.fit == ReadingFit.width,
      );
      if (_layout == null ||
          (_layout!.width - readingWidth).abs() > .01 ||
          _layout!.spacing != widget.settings.spacing) {
        final previous = _layout != null && _controller!.hasClients
            ? _layout!.locate(_controller!.offset)
            : widget.locator;
        _layout = WebtoonLayout(
          widget.reader.manifest.pages,
          readingWidth,
          widget.settings.spacing,
        );
        final visible = _layout!.visible(
          _layout!.offsetFor(previous),
          constraints.maxHeight,
        );
        _visibleRange = (first: visible.first, last: visible.last);
        if (_controller == null) {
          _controller = ScrollController(
            initialScrollOffset: _layout!.offsetFor(previous),
          )..addListener(_scroll);
        } else {
          _restoring = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_controller!.hasClients) return;
            _controller!.jumpTo(
              _layout!
                  .offsetFor(previous)
                  .clamp(0.0, _controller!.position.maxScrollExtent),
            );
            _restoring = false;
            _scroll();
          });
        }
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scroll();
      });
      final currentOffset = _controller!.hasClients
          ? _controller!.offset
          : _layout!.offsetFor(widget.locator);
      final visiblePages = _layout!
          .visible(currentOffset, _viewportHeight)
          .toSet();
      // Quality preset/custom sliders resolved against this device's pixels.
      final pixelRatio = MediaQuery.devicePixelRatioOf(context);
      final budget = WebtoonBudget.resolve(
        widget.settings.webtoonProfile,
        physicalWidth: readingWidth * pixelRatio,
        physicalHeight: constraints.maxHeight * pixelRatio,
        maximumStripScreens: _layout!.maximumScreenSpan(_viewportHeight),
      );
      _cacheExtent =
          widget.reader.prefetch?.policy.paused == true ||
              widget.reader.prefetch?.policy.constrained == true
          ? 0
          : _layout!.cacheExtent(
              currentOffset,
              _viewportHeight,
              // The initial quality estimate is conservative about whole-strip
              // overhang. Fit the requested distance against the actual strip
              // allowances here instead of discarding available decode lead.
              preloadScreens: widget.settings.webtoonProfile.preloadScreens,
              budget: budget,
            );
      final prepared = _layout!.prepared(
        currentOffset,
        _viewportHeight,
        _cacheExtent,
      );
      _preparedRange = (first: prepared.first, last: prepared.last);
      ReaderTrace.sink?.call('window', null, {
        'offset': currentOffset,
        'cacheExtent': _cacheExtent,
        'visibleFirst': visiblePages.first,
        'visibleLast': visiblePages.last,
        'preparedFirst': prepared.first,
        'preparedLast': prepared.last,
        'perScreenBytes': budget.perScreenBytes,
        'memoryBytes': budget.memoryBytes,
        'paused': widget.reader.prefetch?.policy.paused,
        'constrained': widget.reader.prefetch?.policy.constrained,
      });
      // The viewport owns gestures across both gutters; only artwork is narrow.
      return NotificationListener<ScrollNotification>(
        onNotification: _edge.handle,
        child: ListView.builder(
          key: const Key('webtoon-reader'),
          physics: const WebtoonScrollPhysics(),
          controller: _controller,
          padding: EdgeInsets.zero,
          scrollCacheExtent: cachePixels(_cacheExtent),
          addAutomaticKeepAlives: false,
          itemCount: widget.reader.manifest.pages.length,
          itemExtentBuilder: (index, _) =>
              _layout!.height(index) + widget.settings.spacing,
          itemBuilder: (context, index) => Padding(
            padding: EdgeInsets.only(
              left: (constraints.maxWidth - readingWidth) / 2,
              right: (constraints.maxWidth - readingWidth) / 2,
              bottom: widget.settings.spacing,
            ),
            child: ReaderPageImage(
              key: ValueKey(widget.reader.manifest.key(index)),
              manifest: widget.reader.manifest,
              index: index,
              source: widget.reader.source,
              imageQuality: widget.settings.imageQuality,
              deepenBlacks: widget.settings.deepenBlacks,
              prefetch: widget.reader.prefetch,
              telemetry: widget.reader.telemetry,
              fit: ReadingFit.width,
              edgeToEdge: true,
              visible: visiblePages.contains(index),
              decodeBudget: _layout!.decodeBudget(
                index,
                _viewportHeight,
                perScreenBytes: budget.perScreenBytes,
              ),
            ),
          ),
        ),
      );
    },
  );
}
