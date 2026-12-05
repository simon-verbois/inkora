import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/widgets/image_enhancement.dart';
import '../../data/reader_repository.dart';
import '../../domain/paged_layout.dart';
import '../../domain/reader_manifest.dart';
import '../../domain/reading_settings.dart';
import '../reader_page_curl.dart';
import 'paged_decode_warmer.dart';
import 'zoom_spread.dart';

/// Paged (single/spread) reader with page curl, zoom and decode warm-up.
/// Lets the viewport shell turn the mounted paged reader (keys, seek bar).
final class PagedTurnController {
  void Function(int delta)? _turn;

  /// Turns by [delta] spreads; ignored while no paged reader is mounted.
  void turn(int delta) => _turn?.call(delta);
}

class PagedViewport extends StatefulWidget {
  const PagedViewport({
    required this.active,
    required this.turns,
    required this.reader,
    required this.settings,
    required this.background,
    required this.locator,
    required this.layout,
    required this.onPosition,
    required this.onTap,
    required this.onEnd,
    super.key,
  });
  final bool active;
  final PagedTurnController turns;
  final OpenReader reader;
  final ReadingSettings settings;
  final Color background;
  final ReaderLocator locator;
  final PagedLayout layout;
  final void Function(ReaderLocator) onPosition;
  final VoidCallback? onTap;
  final VoidCallback? onEnd;
  @override
  State<PagedViewport> createState() => _PagedViewportState();
}

class _PagedViewportState extends State<PagedViewport>
    with SingleTickerProviderStateMixin {
  late PageController _controller;
  bool _zoomed = false;
  late final _warmer = PagedDecodeWarmer(
    precache: (provider) =>
        precacheImage(provider, context, onError: (_, _) {}),
    canContinue: () => mounted && widget.active,
  );
  late final _motion = AnimationController(vsync: this);
  late final _curlPainter = ReaderPageCurlPainter(_motion, () => _curl);
  ReaderPageCurl? _curl;
  Size _viewportSize = Size.zero;
  int? _dragDelta;
  double _dragLength = 0;
  double _dragTravel = 0;
  ImageEnhancementScope? _enhancement;

  bool get _animationEnabled =>
      widget.settings.pageAnimation && !MediaQuery.disableAnimationsOf(context);

  bool get _curlEnabled =>
      widget.active &&
      _animationEnabled &&
      widget.settings.direction != ReadingDirection.vertical;

  int get _group => widget.layout.groupFor(widget.locator.pageIndex);

  void _turn(int delta) {
    if (_curl != null || _dragDelta != null) return;
    final target = _group + delta;
    if (target >= widget.layout.groups.length) {
      widget.onEnd?.call();
      return;
    }
    if (target < 0) return;
    if (_curlEnabled && !_zoomed && _startCurl(delta)) {
      unawaited(_settleCurl(commit: true));
      return;
    }
    if (_animationEnabled &&
        widget.settings.direction == ReadingDirection.vertical) {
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

  bool _startCurl(int delta, {double? grabY}) {
    final current = _group;
    final target = current + delta;
    if (_viewportSize.isEmpty ||
        target < 0 ||
        target >= widget.layout.groups.length) {
      return false;
    }

    final sourceIndex = widget.layout.groups[current].first;
    final targetIndex = widget.layout.groups[target].first;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    List<ReaderCurlPage> from = [];
    List<ReaderCurlPage> to = [];
    void findSpreads(Element element) {
      final spread = element.widget;
      if (spread is! ZoomSpread) {
        element.visitChildElements(findSpreads);
        return;
      }
      if (spread.indexes.first == sourceIndex) {
        from = ReaderCurlPage.capture(
          element,
          _viewportSize,
          _enhancement,
          pixelRatio,
        );
      } else if (spread.indexes.first == targetIndex) {
        to = ReaderCurlPage.capture(
          element,
          _viewportSize,
          _enhancement,
          pixelRatio,
        );
      }
    }

    context.visitChildElements(findSpreads);
    final rtl = widget.settings.direction == ReadingDirection.rightToLeft;
    final sign = rtl ? -delta.toDouble() : delta.toDouble();
    if (from.isNotEmpty && grabY != null) {
      _dragLength = ReaderPageCurl.outerPage(from, sign).bounds.width;
    }
    if (from.length != widget.layout.groups[current].length ||
        to.length != widget.layout.groups[target].length) {
      for (final page in from.followedBy(to)) {
        page.dispose();
      }
      return false;
    }
    // Resolve every display-effect sheet before the fold animates so no
    // offscreen render lands inside the turn. Cached sheets make this free.
    for (final page in from.followedBy(to)) {
      page.warm();
    }
    _curl = ReaderPageCurl(
      from: from,
      to: to,
      target: target,
      size: _viewportSize,
      background: widget.background,
      sign: sign,
      grabY: grabY,
      twoPages: from.length == 2,
    );
    return true;
  }

  bool _dragCurl(Offset movement, Offset origin) {
    if (_zoomed || !_curlEnabled) return false;
    if (_dragDelta == null) {
      if (_curl != null) return false;
      if (movement.dx.abs() <= math.max(8, movement.dy.abs())) return true;
      final edge = _viewportSize.width * .28;
      final fromEdge = movement.dx < 0
          ? origin.dx >= _viewportSize.width - edge
          : origin.dx <= edge;
      if (!fromEdge) return false;
      final rtl = widget.settings.direction == ReadingDirection.rightToLeft;
      _dragDelta = (rtl ? movement.dx > 0 : movement.dx < 0) ? 1 : -1;
      _dragLength = _viewportSize.width / widget.layout.groups[_group].length;
      _startCurl(_dragDelta!, grabY: origin.dy);
      final available = movement.dx < 0
          ? origin.dx
          : _viewportSize.width - origin.dx;
      // Use the full physical fold travel when there is room. A single page can
      // reach its landing point at the opposite edge of a narrower viewport.
      _dragTravel = available.clamp(_dragLength / 2, 2 * _dragLength);
    }
    final curl = _curl;
    if (curl != null) {
      curl.dragY = movement.dy;
      _motion.value = (-curl.sign * movement.dx / _dragTravel).clamp(0.0, .98);
    }
    return true;
  }

  void _endCurlDrag(Offset movement, Offset velocity) {
    final delta = _dragDelta;
    _dragDelta = null;
    if (delta == null) return;
    final rtl = widget.settings.direction == ReadingDirection.rightToLeft;
    final distance = (rtl ? delta : -delta) * movement.dx;
    final target = _group + delta;
    if (target >= widget.layout.groups.length) {
      if (distance >= _dragLength / 3) widget.onEnd?.call();
      return;
    }
    final progressVelocity = (rtl ? delta : -delta) * velocity.dx / _dragTravel;
    // Project a short coast in either direction. Cap it so a flick still
    // needs to lift part of the page and can never turn more than one leaf.
    final projected =
        distance / _dragTravel + (progressVelocity * .16).clamp(-.34, .34);
    final commit = projected >= .60;
    if (_curl != null) {
      unawaited(
        _settleCurl(
          commit: commit,
          progressVelocity: progressVelocity,
          velocityY: velocity.dy,
        ),
      );
    } else if (commit && target >= 0 && _controller.hasClients) {
      _controller.jumpToPage(target);
    }
  }

  void _cancelCurlDrag() {
    if (_dragDelta != null) _discardCurl();
  }

  Future<void> _settleCurl({
    required bool commit,
    double? progressVelocity,
    double velocityY = 0,
  }) async {
    final curl = _curl!;
    final progress = _motion.value;
    var duration = commit ? 320 - 160 * progress : 165.0;
    Curve curve = Curves.easeOutCubic;
    if (progressVelocity != null) {
      final speed = math.max(
        0.0,
        commit ? progressVelocity : -progressVelocity,
      );
      final remaining = commit ? 1 - progress : progress;
      // Ease to a stop, starting at the finger's speed in the settle direction.
      if (speed > 0) {
        duration = math.min(duration, math.max(100, 2000 * remaining / speed));
      }
      final slope = (speed * duration / (1000 * math.max(.001, remaining)))
          .clamp(0.0, 3.0);
      curve = Cubic(1 / 3, slope / 3, 2 / 3, 1);
    }
    final settleDuration = Duration(milliseconds: duration.round());
    if (progressVelocity != null) {
      curl.release(progress, velocityY, settleDuration);
    }
    try {
      await _motion
          .animateTo(commit ? 1 : 0, duration: settleDuration, curve: curve)
          .orCancel;
    } on TickerCanceled {
      return;
    }
    if (!mounted || !identical(curl, _curl)) return;
    _discardCurl();
    if (commit && _controller.hasClients) _controller.jumpToPage(curl.target);
  }

  void _discardCurl() {
    final curl = _curl;
    _curl = null;
    _dragDelta = null;
    _motion.reset();
    curl?.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enhancement = ImageEnhancementScope.maybeOf(context);
    final effectsChanged =
        (_enhancement?.level, _enhancement?.program) !=
        (enhancement?.level, enhancement?.program);
    if ((!_curlEnabled || effectsChanged) &&
        (_curl != null || _dragDelta != null)) {
      _discardCurl();
    }
    _enhancement = enhancement;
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
    if ((_curl != null || _dragDelta != null) &&
        (!widget.active ||
            oldWidget.settings != widget.settings ||
            oldWidget.layout != widget.layout ||
            oldWidget.locator != widget.locator)) {
      _discardCurl();
    }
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

  bool _dragStartedAtEnd = false;
  double _endDragDistance = 0;

  // PageView may win the gesture arena instead of InteractiveViewer. Only a
  // new forward drag starting at the final group can leave this volume; merely
  // landing on the final group or a ballistic bounce must not trigger handoff.
  bool _endDrag(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification) {
      _dragStartedAtEnd =
          notification.dragDetails != null &&
          !_zoomed &&
          notification.metrics.extentAfter == 0 &&
          widget.layout.groupFor(widget.locator.pageIndex) ==
              widget.layout.groups.length - 1;
      _endDragDistance = 0;
    } else if (_dragStartedAtEnd) {
      if (notification is OverscrollNotification &&
          notification.dragDetails != null) {
        _endDragDistance = math.max(
          0,
          _endDragDistance + notification.overscroll,
        );
      } else if (notification is ScrollUpdateNotification &&
          notification.dragDetails != null) {
        _endDragDistance = math.max(
          0,
          notification.metrics.pixels - notification.metrics.maxScrollExtent,
        );
      } else if (notification is ScrollEndNotification) {
        _dragStartedAtEnd = false;
        if (!_zoomed &&
            _endDragDistance >=
                math.min(80, notification.metrics.viewportDimension * .15)) {
          widget.onEnd?.call();
        }
      }
    }
    return false;
  }

  void _stopWarming() => _warmer.stop();

  @override
  void dispose() {
    if (widget.turns._turn == _turn) widget.turns._turn = null;
    _stopWarming();
    _discardCurl();
    _motion.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      if (_viewportSize != size) {
        _viewportSize = size;
        if (_curl != null || _dragDelta != null) _discardCurl();
      }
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
        onNotification: _endDrag,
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
          physics: _zoomed || _curlEnabled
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
              onTap: widget.onTap,
              onSwipe: _turn,
              onCurlDrag: _curlEnabled ? _dragCurl : null,
              onCurlEnd: _endCurlDrag,
              onCurlCancel: _cancelCurlDrag,
              onZoom: (zoomed) {
                if (mounted && _zoomed != zoomed) {
                  setState(() => _zoomed = zoomed);
                }
              },
            );
          },
        ),
      );

      return Stack(
        fit: StackFit.expand,
        children: [
          pages,
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                key: const Key('reader-page-curl'),
                painter: _curlPainter,
              ),
            ),
          ),
        ],
      );
    },
  );
}
