import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/reader_repository.dart';
import '../../domain/paged_layout.dart';
import '../../domain/reader_manifest.dart';
import '../../domain/reading_settings.dart';
import 'edge_drag.dart';
import 'paged_decode_warmer.dart';
import 'zoom_spread.dart';

/// Paged (single/spread) reader with zoom and decode warm-up.
/// Lets the viewport shell turn the mounted paged reader (keys, seek bar).
final class PagedTurnController {
  void Function(int delta)? _turn;

  /// Turns by [delta] spreads; ignored while no paged reader is mounted.
  void turn(int delta) => _turn?.call(delta);

  final _zoom = ZoomHandle();

  /// Whether the visible spread is magnified. Written by the mounted viewport
  /// when zoom starts or ends, read by tap handlers; never listened to.
  bool zoomed = false;

  /// Double tap: zoom the visible spread around [focal], or back to fit.
  void toggleZoom(Offset focal) => _zoom.toggle(focal);
}

class PagedViewport extends StatefulWidget {
  const PagedViewport({
    required this.active,
    required this.turns,
    required this.reader,
    required this.settings,
    required this.locator,
    required this.layout,
    required this.onPosition,
    required this.onEnd,
    this.onStart,
    super.key,
  });
  final bool active;
  final PagedTurnController turns;
  final OpenReader reader;
  final ReadingSettings settings;
  final ReaderLocator locator;
  final PagedLayout layout;
  final void Function(ReaderLocator) onPosition;
  final VoidCallback? onEnd, onStart;
  @override
  State<PagedViewport> createState() => _PagedViewportState();
}

class _PagedViewportState extends State<PagedViewport> {
  late PageController _controller;
  bool get _zoomed => widget.turns.zoomed;
  set _zoomed(bool value) => widget.turns.zoomed = value;
  late final _warmer = PagedDecodeWarmer(
    precache: (provider) =>
        precacheImage(provider, context, onError: (_, _) {}),
    canContinue: () => mounted && widget.active,
  );
  int get _group => widget.layout.groupFor(widget.locator.pageIndex);

  void _turn(int delta) {
    final target = _group + delta;
    if (target >= widget.layout.groups.length) {
      widget.onEnd?.call();
      return;
    }
    if (target < 0) {
      widget.onStart?.call();
      return;
    }
    // The only page-turn animation is the slide a swipe already uses.
    if (!MediaQuery.disableAnimationsOf(context)) {
      unawaited(
        _controller.animateToPage(
          target,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        ),
      );
    } else {
      _controller.jumpToPage(target);
    }
  }

  void _prefetch(double width, double height, double pixelRatio) {
    final session = widget.reader.prefetch;
    if (session == null || !widget.active) return;
    session.suspend(false);
    final group = widget.layout.pagesFor(widget.locator.pageIndex);
    session.update(group.first, visiblePages: group.length);
    _warmer.warm(
      session: session,
      layout: widget.layout,
      pageIndex: widget.locator.pageIndex,
      settings: widget.settings,
      width: width,
      height: height,
      pixelRatio: pixelRatio,
    );
  }

  @override
  void initState() {
    super.initState();
    widget.turns._turn = _turn;
    widget.turns.zoomed = false;
    _controller = PageController(
      initialPage: widget.layout.groupFor(widget.locator.pageIndex),
    );
  }

  @override
  void didUpdateWidget(PagedViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.turns, widget.turns)) {
      if (oldWidget.turns._turn == _turn) oldWidget.turns._turn = null;
      widget.turns._turn = _turn;
    }
    if (oldWidget.active != widget.active) _stopWarming();
    final page = widget.layout.groupFor(widget.locator.pageIndex);
    if (_controller.hasClients && _controller.page?.round() != page) {
      _zoomed = false;
      // The locator already names this group (re-pairing, rotation, slider):
      // the jump runs during build, so it must not report a page change back
      // to the parent (that would call setState mid-build).
      _programmaticJump = true;
      try {
        _controller.jumpToPage(page);
      } finally {
        _programmaticJump = false;
      }
    }
  }

  bool _programmaticJump = false;

  // PageView may win the gesture arena instead of InteractiveViewer. Only a
  // new drag starting at the first or last group can leave this volume; merely
  // landing on it or a ballistic bounce must not trigger handoff.
  late final _edge = EdgeDrag(
    enabled: () => !_zoomed,
    atStart: () => widget.layout.groupFor(widget.locator.pageIndex) == 0,
    atEnd: () =>
        widget.layout.groupFor(widget.locator.pageIndex) ==
        widget.layout.groups.length - 1,
    onStart: () => widget.onStart?.call(),
    onEnd: () => widget.onEnd?.call(),
  );

  void _stopWarming() => _warmer.stop();

  @override
  void dispose() {
    if (widget.turns._turn == _turn) {
      widget.turns
        .._turn = null
        ..zoomed = false;
    }
    _stopWarming();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _prefetch(
            constraints.maxWidth,
            constraints.maxHeight,
            MediaQuery.devicePixelRatioOf(context),
          );
        }
      });
      final pages = NotificationListener<ScrollNotification>(
        onNotification: _edge.handle,
        child: PageView.builder(
          key: const Key('paged-reader'),
          controller: _controller,
          // Keep the neighbouring spreads mounted (and decoding) so a swipe
          // reveals finished images instead of starting work mid-gesture.
          allowImplicitScrolling: true,
          itemCount: widget.layout.groups.length,
          reverse: widget.settings.direction == ReadingDirection.rightToLeft,
          scrollDirection:
              widget.settings.direction == ReadingDirection.vertical
              ? Axis.vertical
              : Axis.horizontal,
          physics: _zoomed
              ? const NeverScrollableScrollPhysics()
              : const PageScrollPhysics(),
          onPageChanged: (page) {
            if (_programmaticJump) return;
            _zoomed = false;
            widget.onPosition(ReaderLocator(widget.layout.groups[page].last));
          },
          itemBuilder: (context, group) {
            final indexes = widget.layout.groups[group];
            return ZoomSpread(
              key: ValueKey(indexes.first),
              reader: widget.reader,
              indexes: indexes,
              fit: widget.settings.fit,
              imageQuality: widget.settings.imageQuality,
              deepenBlacks: widget.settings.deepenBlacks,
              spacing: widget.settings.spacing,
              reverse:
                  widget.settings.direction == ReadingDirection.rightToLeft,
              visible:
                  widget.layout.groupFor(widget.locator.pageIndex) == group,
              direction: widget.settings.direction,
              onSwipe: _turn,
              zoomHandle: widget.turns._zoom,
              onZoom: (zoomed) {
                if (mounted && _zoomed != zoomed) {
                  setState(() => _zoomed = zoomed);
                }
              },
            );
          },
        ),
      );

      return pages;
    },
  );
}
