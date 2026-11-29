import '../../features/library/presentation/progress_format.dart';
import 'reader_chrome.dart';
import 'reading_colors.dart';
import '../../app/l10n/app_strings.dart';
import '../../app/icons/inkora_icons.dart';
import '../../app/widgets/image_enhancement.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';

import '../data/reader_repository.dart';
import '../application/reader_network_policy.dart';
import '../domain/reader_manifest.dart';
import '../domain/reading_settings.dart';
import '../domain/webtoon_layout.dart';
import '../domain/reader_trace.dart';
import '../domain/paged_layout.dart';
import 'reader_page_image.dart';
import 'reader_page_curl.dart';
import 'webtoon_scroll_physics.dart';
import 'reader_image_provider.dart';
import 'reader_content_bounds.dart';
import '../domain/page_content_bounds.dart';
import '../domain/content_key.dart';

class ReaderViewport extends StatefulWidget {
  const ReaderViewport({
    required this.reader,
    required this.settings,
    required this.saveLocator,
    this.controlsVisible = true,
    this.active = true,
    this.onToggleControls,
    this.onLocatorChanged,
    this.onToggleSpreadOffset,
    this.controlsActions,
    this.navigation,
    this.onEnd,
    super.key,
  });
  final ValueNotifier<ReaderLocator?>? navigation;
  final VoidCallback? onEnd;
  final OpenReader reader;
  final ReadingSettings settings;
  final Future<void> Function(ReaderLocator) saveLocator;
  final bool controlsVisible;

  /// Pause speculative work while a parent page is opening, visible or closing.
  final bool active;
  final VoidCallback? onToggleControls;
  final ValueChanged<ReaderLocator>? onLocatorChanged;

  /// Flips the book's one-page spread offset (persisted by the screen).
  final VoidCallback? onToggleSpreadOffset;
  final Widget? controlsActions;
  @override
  State<ReaderViewport> createState() => _ReaderViewportState();
}

class _ReaderViewportState extends State<ReaderViewport>
    with WidgetsBindingObserver {
  late ReaderLocator _locator;
  late final ValueNotifier<ReaderLocator> _controlPosition;
  final _focus = FocusNode();
  Timer? _saveTimer;
  StreamSubscription<ReaderNetworkSnapshot>? _policy;
  Future<void> _writes = Future.value();
  bool _saveFailed = false;
  PagedLayout? _pagedLayout;
  final _pagedKey = GlobalKey<_PagedViewportState>();
  bool _resumed = true;
  bool get _active => widget.active && _resumed;

  void _syncActivity() {
    widget.reader.prefetch?.suspend(!_active);
    if (_active) {
      if (_policy == null && widget.reader.prefetch != null) _watchPolicy();
    } else {
      unawaited(_policy?.cancel());
      _policy = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _locator = widget.reader.locator;
    _controlPosition = ValueNotifier(_locator);
    widget.navigation?.addListener(_navigate);
    WidgetsBinding.instance.addObserver(this);
    if (widget.reader.prefetch != null) {
      widget.reader.prefetch!.policy.paused = true;
      _syncActivity();
    }
    ReaderDecodedCache.retainRevision(
      widget.reader.manifest.accountId,
      widget.reader.manifest.bookId,
      widget.reader.manifest.revision,
    );
  }

  /// Android pushes policy changes; other platforms poll inside the stream.
  void _watchPolicy() {
    unawaited(_policy?.cancel());
    _policy = ReaderNetworkPolicy.watch().listen(_networkPolicy);
  }

  void _networkPolicy(ReaderNetworkSnapshot snapshot) {
    if (mounted && _active) {
      final policy = widget.reader.prefetch?.policy;
      final changed =
          policy != null &&
          (policy.constrained != snapshot.constrained ||
              policy.paused != snapshot.paused);
      widget.reader.prefetch?.configureNetwork(
        constrained: snapshot.constrained,
        paused: snapshot.paused,
      );
      if (changed) setState(() {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final before = _active;
    _resumed = state == AppLifecycleState.resumed;
    _syncActivity();
    if (before != _active ||
        (_active && widget.settings.fit == ReadingFit.content)) {
      setState(() {});
    }
  }

  void _save() {
    final locator = _locator;
    final saveLocator = widget.saveLocator;
    _writes = _writes.then((_) => saveLocator(locator)).catchError((Object _) {
      if (mounted && !_saveFailed) setState(() => _saveFailed = true);
    });
  }

  void _position(ReaderLocator locator, {bool immediate = false}) {
    final pageChanged = locator.pageIndex != _locator.pageIndex;
    if (immediate || widget.settings.mode != ReadingMode.webtoon) {
      if (pageChanged || immediate) {
        setState(() => _locator = locator);
      } else {
        _locator = locator;
      }
    } else {
      _locator = locator;
    }
    if (pageChanged || immediate) _controlPosition.value = locator;
    widget.onLocatorChanged?.call(locator);
    _saveTimer?.cancel();
    if (immediate || widget.settings.mode != ReadingMode.webtoon) {
      _save();
    } else {
      _saveTimer = Timer(const Duration(milliseconds: 180), _save);
    }
  }

  void _jump(int page) => _position(
    ReaderLocator(page.clamp(0, widget.reader.manifest.pages.length - 1)),
    immediate: true,
  );
  void _navigate() {
    final value = widget.navigation?.value;
    if (value != null) _position(value, immediate: true);
  }

  @override
  void didUpdateWidget(ReaderViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _syncActivity();
    if (oldWidget.navigation != widget.navigation) {
      oldWidget.navigation?.removeListener(_navigate);
      widget.navigation?.addListener(_navigate);
    }
  }

  void _advance(int delta) {
    final atEnd = widget.settings.mode == ReadingMode.webtoon
        ? _locator.pageIndex == widget.reader.manifest.pages.length - 1
        : _pagedLayout != null &&
              _pagedLayout!.groupFor(_locator.pageIndex) ==
                  _pagedLayout!.groups.length - 1;
    if (delta > 0 && atEnd && widget.onEnd != null) {
      widget.onEnd!();
      return;
    }

    if (widget.settings.mode == ReadingMode.webtoon || _pagedLayout == null) {
      _jump(_locator.pageIndex + delta);
    } else {
      _pagedKey.currentState?._turn(delta);
    }
  }

  @override
  void dispose() {
    widget.navigation?.removeListener(_navigate);
    _saveTimer?.cancel();
    unawaited(_policy?.cancel());
    _save();
    widget.reader.prefetch?.suspend(true);
    WidgetsBinding.instance.removeObserver(this);
    _focus.dispose();
    _controlPosition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.reader.manifest.pages.length;
    final settings = widget.settings;
    final background = switch (settings.background) {
      ReadingBackground.black => Colors.black,
      ReadingBackground.white => Colors.white,
      ReadingBackground.sepia => const Color(0xffeee2c8),
      final background => background.paperColor,
    };
    return LayoutBuilder(
      builder: (context, viewport) {
        final isWebtoon = settings.mode == ReadingMode.webtoon;
        final doubles = settings.useDoublePages(
          viewport.maxWidth,
          viewport.maxHeight,
        );
        final offset = settings.spreadOffset ? 1 : 0;
        if (!isWebtoon &&
            (_pagedLayout?.dimensions != widget.reader.manifest.pages ||
                _pagedLayout?.doublePages != doubles ||
                _pagedLayout?.offset != offset)) {
          _pagedLayout = PagedLayout(
            widget.reader.manifest.pages,
            doublePages: doubles,
            offset: offset,
          );
        }
        return Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: (_, event) {
            if (!_active || event is! KeyDownEvent) {
              return KeyEventResult.ignored;
            }
            final key = event.logicalKey;
            // Focused controls own activation and navigation keys. Escape
            // still dismisses the reader overlay from within its controls.
            if (!_focus.hasPrimaryFocus && key != LogicalKeyboardKey.escape) {
              return KeyEventResult.ignored;
            }
            final reverse = settings.direction == ReadingDirection.rightToLeft;
            switch (key) {
              case LogicalKeyboardKey.space:
              case LogicalKeyboardKey.escape when widget.controlsVisible:
                final toggle = widget.onToggleControls;
                if (toggle == null) return KeyEventResult.ignored;
                toggle();
              case LogicalKeyboardKey.arrowRight:
                _advance(reverse ? -1 : 1);
              case LogicalKeyboardKey.arrowLeft:
                _advance(reverse ? 1 : -1);
              case LogicalKeyboardKey.arrowDown:
              case LogicalKeyboardKey.pageDown:
                _advance(1);
              case LogicalKeyboardKey.arrowUp:
              case LogicalKeyboardKey.pageUp:
                _advance(-1);
              case LogicalKeyboardKey.home:
                _jump(0);
              case LogicalKeyboardKey.end:
                _jump(count - 1);
              default:
                return KeyEventResult.ignored;
            }
            return KeyEventResult.handled;
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onToggleControls,
                // Screen readers announce what the page tap does.
                child: Semantics(
                  label: context.tr('Reading controls'),
                  child: ColoredBox(
                    color: background,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        return settings.mode == ReadingMode.webtoon
                            ? _WebtoonViewport(
                                active: _active,
                                key: ValueKey(
                                  'webtoon-${widget.reader.manifest.revision}',
                                ),
                                reader: widget.reader,
                                settings: settings,
                                locator: _locator,
                                onPosition: _position,
                              )
                            : _PagedViewport(
                                active: _active,
                                key: _pagedKey,
                                reader: widget.reader,
                                background: background,
                                settings: settings,
                                locator: _locator,
                                layout: _pagedLayout!,
                                onPosition: _position,
                                onTap: widget.onToggleControls,
                                onEnd: widget.onEnd,
                              );
                      },
                    ),
                  ),
                ),
              ),
              if (widget.controlsVisible)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ValueListenableBuilder<ReaderLocator>(
                    valueListenable: _controlPosition,
                    builder: (context, position, _) {
                      final pages = isWebtoon
                          ? [position.pageIndex]
                          : _pagedLayout!.pagesFor(position.pageIndex);
                      final hasPrevious = isWebtoon
                          ? position.pageIndex > 0
                          : _pagedLayout!.groupFor(position.pageIndex) > 0;
                      final hasNext = isWebtoon
                          ? position.pageIndex < count - 1
                          : _pagedLayout!.groupFor(position.pageIndex) <
                                _pagedLayout!.groups.length - 1;
                      return Align(
                        alignment: Alignment.bottomCenter,
                        child: ReaderPanel(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_saveFailed)
                                const LText(
                                  'Reading position could not be saved.',
                                ),
                              ReaderProgressLine(
                                position: pageShortLabel(
                                  AppStrings.of(context),
                                  pages.first,
                                  pages.last,
                                ),
                                detail: readerRemainingLabel(
                                  AppStrings.of(context),
                                  last: pages.last,
                                  count: count,
                                ),
                              ),
                              ReaderSeekBar(
                                position: position.pageIndex,
                                count: count,
                                previewLabel: (page) => pagePositionLabel(
                                  AppStrings.of(context),
                                  page,
                                  count,
                                ),
                                onSeek: _jump,
                                onPrevious: hasPrevious
                                    ? () => _advance(-1)
                                    : null,
                                onNext: hasNext || widget.onEnd != null
                                    ? () => _advance(1)
                                    : null,
                                previewBuilder: (page) => SizedBox(
                                  height: 110,
                                  width: 90,
                                  child: ReaderPageImage(
                                    manifest: widget.reader.manifest,
                                    index: page,
                                    source: widget.reader.source,
                                    visible: false,
                                    decodeBudget: 128 * 1024,
                                  ),
                                ),
                                trailing:
                                    !isWebtoon &&
                                        doubles &&
                                        widget.onToggleSpreadOffset != null
                                    ? IconButton(
                                        key: const Key('reader-spread-offset'),
                                        tooltip: context.tr(
                                          settings.spreadOffset
                                              ? 'Pair pages from the first page'
                                              : 'Shift page pairing by one',
                                        ),
                                        isSelected: settings.spreadOffset,
                                        onPressed: widget.onToggleSpreadOffset,
                                        icon: const Icon(
                                          InkIcons.arrowsLeftRight,
                                        ),
                                      )
                                    : null,
                              ),
                              if (widget.controlsActions != null) ...[
                                widget.controlsActions!,
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Spreads decoded ahead of the current one in the reading direction.
const pagedDecodeAhead = 3;

class _PagedViewport extends StatefulWidget {
  const _PagedViewport({
    required this.active,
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
  final OpenReader reader;
  final ReadingSettings settings;
  final Color background;
  final ReaderLocator locator;
  final PagedLayout layout;
  final void Function(ReaderLocator) onPosition;
  final VoidCallback? onTap;
  final VoidCallback? onEnd;
  @override
  State<_PagedViewport> createState() => _PagedViewportState();
}

class _PagedViewportState extends State<_PagedViewport>
    with SingleTickerProviderStateMixin {
  late PageController _controller;
  bool _zoomed = false;
  StreamSubscription<ContentKey>? _warmSubscription;
  VoidCallback? _resumeWarming;
  bool _decoding = false;
  int _warmGeneration = 0;
  Object? _lastWarm;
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
    List<ReaderCurlPage> from = [];
    List<ReaderCurlPage> to = [];
    void findSpreads(Element element) {
      final spread = element.widget;
      if (spread is! _ZoomSpread) {
        element.visitChildElements(findSpreads);
        return;
      }
      if (spread.indexes.first == sourceIndex) {
        from = ReaderCurlPage.capture(element, _viewportSize, _enhancement);
      } else if (spread.indexes.first == targetIndex) {
        to = ReaderCurlPage.capture(element, _viewportSize, _enhancement);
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
    final target = (
      session,
      group.first,
      widget.layout.offset,
      widget.layout.doublePages,
      width,
      height,
      pixelRatio,
      widget.settings.spacing,
      widget.settings.fit,
      session.policy.direction,
    );
    if (_lastWarm == target) return;
    _stopWarming();
    _lastWarm = target;
    final generation = _warmGeneration;
    // Decode the next spreads ahead (nearest first) so fast consecutive swipes
    // land on ready images; the adjacent spreads are also mounted by the
    // PageView. One speculative codec at a time; bytes are awaited from the
    // encoded prefetch, and results from a stale generation are evicted.
    final current = widget.layout.groupFor(widget.locator.pageIndex);
    final step = session.policy.direction;
    final targets = {
      for (var distance = 1; distance <= pagedDecodeAhead; distance++)
        if (current + step * distance >= 0 &&
            current + step * distance < widget.layout.groups.length)
          for (final page in widget.layout.groups[current + step * distance])
            session.manifest.key(page): current + step * distance,
    };
    if (targets.isEmpty) return;

    Future<void> warmNext() async {
      if (!mounted ||
          !widget.active ||
          generation != _warmGeneration ||
          _decoding) {
        return;
      }
      final key = targets.keys.where(session.memory.contains).firstOrNull;
      if (key == null) return;
      final bytes = session.memory.get(key)!;
      final groupIndex = targets.remove(key)!;
      final pageIndex = key.pageIndex;
      final groupPages = widget.layout.groups[groupIndex];
      final crops = [
        for (final index in groupPages)
          widget.settings.fit == ReadingFit.content
              ? ReaderContentBounds.cache.peek(
                      widget.reader.manifest.key(index),
                    ) ??
                    PageContentBounds.full
              : PageContentBounds.full,
      ];
      final geometry = SpreadGeometry(
        [
          for (var slot = 0; slot < groupPages.length; slot++)
            crops[slot].dimensionsFor(
              widget.reader.manifest.pages[groupPages[slot]],
            ),
        ],
        width,
        height,
        spacing: widget.settings.spacing,
        fitWidth: widget.settings.fit == ReadingFit.width,
      );
      // Same decode size/key as the mounted ReaderPageImage will request.
      final size = readerDecodeSize(
        widget.reader.manifest.pages[pageIndex],
        geometry.widths[groupPages.indexOf(pageIndex)] *
            pixelRatio /
            crops[groupPages.indexOf(pageIndex)].width,
      );
      final provider = ReaderImageProvider(
        bytes,
        size.width,
        size.height,
        onDecoded: session.policy.network.observeDecode,
      );
      _decoding = true;
      try {
        await precacheImage(provider, context, onError: (_, _) {});
      } finally {
        _decoding = false;
        if (!mounted || generation != _warmGeneration) {
          ReaderDecodedCache.evict(provider.imageKey);
        } else if (targets.isEmpty) {
          unawaited(_warmSubscription?.cancel());
          _warmSubscription = null;
          _resumeWarming = null;
        }
        _resumeWarming?.call();
      }
    }

    _resumeWarming = () => unawaited(warmNext());
    _warmSubscription = session.memory.insertions.listen((key) {
      if (targets.containsKey(key)) unawaited(warmNext());
    });
    _resumeWarming!();
  }

  @override
  void initState() {
    super.initState();
    _controller = PageController(
      initialPage: widget.layout.groupFor(widget.locator.pageIndex),
    );
  }

  @override
  void didUpdateWidget(_PagedViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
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

  void _stopWarming() {
    unawaited(_warmSubscription?.cancel());
    _warmSubscription = null;
    _resumeWarming = null;
    _warmGeneration++;
    _lastWarm = null;
  }

  @override
  void dispose() {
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
            return _ZoomSpread(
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

class _ZoomSpread extends StatefulWidget {
  const _ZoomSpread({
    required this.reader,
    required this.imageQuality,
    required this.deepenBlacks,
    required this.indexes,
    required this.spacing,
    required this.reverse,
    required this.fit,
    required this.onZoom,
    required this.onTap,
    required this.visible,
    required this.direction,
    required this.onSwipe,
    required this.onCurlDrag,
    required this.onCurlEnd,
    required this.onCurlCancel,
    super.key,
  });
  final OpenReader reader;
  final Map<RasterFormat, RasterQuality> imageQuality;
  final bool deepenBlacks;
  final List<int> indexes;
  final double spacing;
  final bool reverse;
  final ReadingFit fit;
  final ValueChanged<bool> onZoom;
  final bool visible;
  final ReadingDirection direction;
  final ValueChanged<int> onSwipe;
  final bool Function(Offset movement, Offset origin)? onCurlDrag;
  final void Function(Offset movement, Offset velocity) onCurlEnd;
  final VoidCallback onCurlCancel;
  final VoidCallback? onTap;
  @override
  State<_ZoomSpread> createState() => _ZoomSpreadState();
}

class _ZoomSpreadState extends State<_ZoomSpread> {
  final _transform = TransformationController();
  Offset _pan = Offset.zero;
  Offset? _pointerOrigin;
  Offset _panOrigin = Offset.zero;
  bool _dragCancelled = false;
  int _pointers = 0;
  bool _startedZoomed = false;
  Size? _viewportSize;
  ReadingFit? _fittedMode;

  /// Settled zoom step used for decode resolution; updated when a gesture
  /// ends (not per pinch frame) and reset when the transform returns to 1.
  double _decodeZoom = 1;
  final _bounds = <ContentKey, PageContentBounds>{};
  List<PageContentBounds>? _appliedBounds;

  void _contentBounds(ContentKey key, PageContentBounds bounds) {
    if (!mounted ||
        widget.fit != ReadingFit.content ||
        !widget.indexes.any(
          (index) => widget.reader.manifest.key(index) == key,
        )) {
      return;
    }
    if (_bounds[key] == bounds) return;
    _bounds[key] = bounds;
    if (widget.indexes.every(
          (index) => _bounds.containsKey(widget.reader.manifest.key(index)),
        ) &&
        _transform.value.getMaxScaleOnAxis() <= 1.01) {
      void refresh() {
        if (mounted && widget.fit == ReadingFit.content) setState(() {});
      }

      // Async completion normally happens between frames. A cache hit while
      // mounting may arrive during build; defer only that case.
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) => refresh());
      } else {
        refresh();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _transform.addListener(_zoom);
  }

  void _zoom() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (!zoomed && _decodeZoom != 1) setState(() => _decodeZoom = 1);
    widget.onZoom(zoomed);
  }

  void _settleZoom() {
    final step = zoomDecodeStep(_transform.value.getMaxScaleOnAxis());
    if (step != _decodeZoom) setState(() => _decodeZoom = step);
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = Size(constraints.maxWidth, constraints.maxHeight);
      if (_viewportSize != null &&
          (_viewportSize != size || _fittedMode != widget.fit)) {
        // Keep page/image state while discarding a transform tied to the old viewport.
        _transform.removeListener(_zoom);
        _transform.value = Matrix4.identity();
        _transform.addListener(_zoom);
        _decodeZoom = 1;
        _pan = Offset.zero;
        _pointers = 0;
        _startedZoomed = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onZoom(false);
        });
      }
      _viewportSize = size;
      _fittedMode = widget.fit;
      final candidates = [
        for (final index in widget.indexes)
          _bounds[widget.reader.manifest.key(index)] ??
              ReaderContentBounds.cache.peek(widget.reader.manifest.key(index)),
      ];
      if (widget.fit != ReadingFit.content) {
        _appliedBounds = null;
      } else if (_transform.value.getMaxScaleOnAxis() <= 1.01 &&
          candidates.every((bounds) => bounds != null)) {
        _appliedBounds = candidates.cast<PageContentBounds>();
      }
      final crops = _appliedBounds?.length == widget.indexes.length
          ? _appliedBounds!
          : [for (final _ in widget.indexes) PageContentBounds.full];
      final pages = [
        for (var slot = 0; slot < widget.indexes.length; slot++)
          crops[slot].dimensionsFor(
            widget.reader.manifest.pages[widget.indexes[slot]],
          ),
      ];
      final geometry = SpreadGeometry(
        pages,
        constraints.maxWidth,
        constraints.maxHeight,
        spacing: widget.spacing,
        fitWidth: widget.fit == ReadingFit.width,
      );
      final order = [for (var i = 0; i < widget.indexes.length; i++) i];
      if (widget.reverse) order.sort((a, b) => b.compareTo(a));
      final spread = SizedBox(
        key: ValueKey('spread-${widget.indexes.first}'),
        width: geometry.width,
        height: geometry.height,
        child: Row(
          children: [
            for (var slot = 0; slot < order.length; slot++) ...[
              if (slot > 0) SizedBox(width: geometry.gap),
              SizedBox(
                width: geometry.widths[order[slot]],
                height: geometry.height,
                child: ReaderPageImage(
                  key: ValueKey(
                    widget.reader.manifest.key(widget.indexes[order[slot]]),
                  ),
                  manifest: widget.reader.manifest,
                  index: widget.indexes[order[slot]],
                  source: widget.reader.source,
                  imageQuality: widget.imageQuality,
                  deepenBlacks: widget.deepenBlacks,
                  visible: widget.visible,
                  prefetch: widget.reader.prefetch,
                  telemetry: widget.reader.telemetry,
                  fit: widget.fit,
                  contentBounds: crops[order[slot]],
                  onContentBounds: _contentBounds,
                  edgeToEdge: true,
                  zoom: widget.visible ? _decodeZoom : 1,
                ),
              ),
            ],
          ],
        ),
      );
      return Listener(
        onPointerDown: (event) => _pointerOrigin = event.localPosition,
        onPointerCancel: (_) {
          _dragCancelled = true;
          if (widget.visible && widget.onCurlDrag != null) {
            widget.onCurlCancel();
          }
        },
        child: InteractiveViewer(
          transformationController: _transform,
          minScale: 1,
          maxScale: 4,
          onInteractionStart: (details) {
            _pan = Offset.zero;
            _panOrigin = _pointerOrigin ?? details.localFocalPoint;
            _dragCancelled = false;
            _pointers = details.pointerCount;
            _startedZoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
          },
          onInteractionUpdate: (details) {
            _pointers = math.max(_pointers, details.pointerCount);
            _pan = details.localFocalPoint - _panOrigin;
            if (!widget.visible || _startedZoomed || _dragCancelled) return;
            if (_pointers == 1) {
              _dragCancelled =
                  widget.onCurlDrag?.call(_pan, _panOrigin) == false;
            } else if (widget.onCurlDrag != null && _pointers > 1) {
              _dragCancelled = true;
              widget.onCurlCancel();
            }
          },
          onInteractionEnd: (details) {
            _settleZoom();
            if (widget.visible &&
                widget.onCurlDrag != null &&
                details.pointerCount > 0) {
              _dragCancelled = true;
              widget.onCurlCancel();
            }
            // InteractiveViewer can win the gesture arena before PageView. Route
            // its unzoomed one-finger drag as a page turn; pinch/pan stays local.
            if (!widget.visible ||
                _dragCancelled ||
                _startedZoomed ||
                _pointers != 1 ||
                _transform.value.getMaxScaleOnAxis() > 1.01) {
              return;
            }
            if (widget.onCurlDrag != null) {
              widget.onCurlEnd(_pan, details.velocity.pixelsPerSecond);
              return;
            }
            final vertical = widget.direction == ReadingDirection.vertical;
            final primary = vertical ? _pan.dy : _pan.dx;
            final secondary = vertical ? _pan.dx : _pan.dy;
            final extent = vertical
                ? constraints.maxHeight
                : constraints.maxWidth;
            final committed =
                primary.abs() >= math.min(80, extent * .15) &&
                primary.abs() > secondary.abs();
            final forward = widget.direction == ReadingDirection.rightToLeft
                ? primary > 0
                : primary < 0;
            final delta = forward ? 1 : -1;
            if (committed) widget.onSwipe(delta);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Semantics(
              label: context.tr('Reading controls'),
              child: SizedBox.expand(
                child: widget.fit == ReadingFit.width
                    ? SingleChildScrollView(child: spread)
                    : Center(child: spread),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _WebtoonViewport extends StatefulWidget {
  const _WebtoonViewport({
    required this.active,
    required this.reader,
    required this.settings,
    required this.locator,
    required this.onPosition,
    super.key,
  });
  final bool active;
  final OpenReader reader;
  final ReadingSettings settings;
  final ReaderLocator locator;
  final ValueChanged<ReaderLocator> onPosition;
  @override
  State<_WebtoonViewport> createState() => _WebtoonViewportState();
}

class _WebtoonViewportState extends State<_WebtoonViewport> {
  ScrollController? _controller;
  WebtoonLayout? _layout;
  double _viewportHeight = 0;
  bool _restoring = false;
  ({int first, int last})? _visibleRange;
  ({int first, int last})? _preparedRange;
  double _cacheExtent = 0;
  ReaderLocator? _lastReported;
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
    _lastReported = locator;
    widget.onPosition(locator);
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
  void didUpdateWidget(_WebtoonViewport oldWidget) {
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
      return Center(
        child: SizedBox(
          width: readingWidth,
          child: ListView.builder(
            key: const Key('webtoon-reader'),
            physics: const WebtoonScrollPhysics(),
            controller: _controller,
            padding: EdgeInsets.zero,
            scrollCacheExtent: ScrollCacheExtent.pixels(_cacheExtent),
            addAutomaticKeepAlives: false,
            itemCount: widget.reader.manifest.pages.length,
            itemExtentBuilder: (index, _) =>
                _layout!.height(index) + widget.settings.spacing,
            itemBuilder: (context, index) => Padding(
              padding: EdgeInsets.only(bottom: widget.settings.spacing),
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
        ),
      );
    },
  );
}
