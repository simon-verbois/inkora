import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_strings.dart';
import '../../features/library/presentation/progress_format.dart';
import '../application/reader_network_policy.dart';
import '../data/reader_repository.dart';
import '../domain/paged_layout.dart';
import '../domain/reader_device_preferences.dart';
import '../domain/reader_manifest.dart';
import '../domain/reading_settings.dart';
import 'reader_chrome.dart';
import 'reader_image_provider.dart';
import 'reader_page_image.dart';
import 'reader_progress_writer.dart';
import 'reader_tap_detector.dart';
import 'reading_colors.dart';
import 'spread_pairing_icon.dart';
import 'viewport/paged_viewport.dart';
import 'viewport/webtoon_viewport.dart';

export 'viewport/paged_decode_warmer.dart' show pagedDecodeAhead;

class ReaderViewport extends StatefulWidget {
  const ReaderViewport({
    required this.reader,
    required this.settings,
    required this.saveLocator,
    this.controlsVisible = true,
    this.controls,
    this.active = true,
    this.onToggleControls,
    this.onLocatorChanged,
    this.onToggleSpreadOffset,
    this.controlsActions,
    this.navigation,
    this.onEnd,
    this.onStart,
    this.device = const ReaderDevicePreferences(),
    super.key,
  });
  final ValueNotifier<ReaderLocator?>? navigation;

  /// Edge-tap and double-tap behavior (device preferences).
  final ReaderDevicePreferences device;
  final VoidCallback? onEnd, onStart;
  final OpenReader reader;
  final ReadingSettings settings;
  final Future<void> Function(ReaderLocator) saveLocator;
  final bool controlsVisible;

  /// Live controls visibility. When provided it replaces [controlsVisible],
  /// so toggling the overlay rebuilds only the overlay, never the page stack.
  final ValueListenable<bool>? controls;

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
  StreamSubscription<ReaderNetworkSnapshot>? _policy;

  /// Paged turns save at once; webtoon scrolling is debounced. A failure
  /// banner is cleared by the next successful save; only the panel listens.
  late final ReaderProgressWriter<ReaderLocator> _progress;
  late final _fixedControls = ValueNotifier(widget.controlsVisible);
  ValueListenable<bool> get _controls => widget.controls ?? _fixedControls;
  PagedLayout? _pagedLayout;
  final _pagedKey = GlobalKey();
  final _pagedTurns = PagedTurnController();
  bool _resumed = true;
  Size _surface = Size.zero;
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
    _progress = ReaderProgressWriter(
      save: (locator) => widget.saveLocator(locator),
      delay: const Duration(milliseconds: 180),
    );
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
    _progress.schedule(
      locator,
      immediate: immediate || widget.settings.mode != ReadingMode.webtoon,
    );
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
    _fixedControls.value = widget.controlsVisible;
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
    final atStart = widget.settings.mode == ReadingMode.webtoon
        ? _locator.pageIndex == 0
        : _pagedLayout != null &&
              _pagedLayout!.groupFor(_locator.pageIndex) == 0;
    if (delta < 0 && atStart && widget.onStart != null) {
      widget.onStart!();
      return;
    }

    if (widget.settings.mode == ReadingMode.webtoon || _pagedLayout == null) {
      _jump(_locator.pageIndex + delta);
    } else {
      _pagedTurns.turn(delta);
    }
  }

  /// One deliberate tap. Runs once per tap; reads only fields, so a tap never
  /// rebuilds the page stack.
  void _tapAt(Offset position) {
    final settings = widget.settings;
    final result = readerTapResult(
      position: position,
      size: _surface,
      edgeTap: widget.device.edgeTap,
      direction: settings.mode == ReadingMode.webtoon
          ? ReadingDirection.vertical
          : settings.direction,
      reverse: widget.device.reverseEdgeTaps,
      zoomed: _pagedTurns.zoomed,
    );
    switch (result) {
      case ReaderTapResult.toggleControls:
        widget.onToggleControls?.call();
      case ReaderTapResult.previous:
        _advance(-1);
      case ReaderTapResult.next:
        _advance(1);
    }
  }

  void _doubleTapAt(Offset position) => _pagedTurns.toggleZoom(position);

  @override
  void dispose() {
    widget.navigation?.removeListener(_navigate);
    unawaited(_policy?.cancel());
    _progress
      ..schedule(_locator, immediate: true)
      ..dispose();
    widget.reader.prefetch?.suspend(true);
    WidgetsBinding.instance.removeObserver(this);
    _focus.dispose();
    _controlPosition.dispose();
    _fixedControls.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.reader.manifest.pages.length;
    final settings = widget.settings;
    // Raster pages sit on true white; ebooks keep their warmer paper tone.
    final background = settings.background.artworkColor;
    return LayoutBuilder(
      builder: (context, viewport) {
        _surface = viewport.biggest;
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
              case LogicalKeyboardKey.escape when _controls.value:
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
              // Screen readers announce what the page tap does.
              ReaderTapDetector(
                onTap: widget.onToggleControls,
                onTapAt: widget.device.edgeTap == ReaderEdgeTap.controls
                    ? null
                    : _tapAt,
                onDoubleTapAt: widget.device.doubleTapZoom && !isWebtoon
                    ? _doubleTapAt
                    : null,
                semanticLabel: context.tr('Reading controls'),
                child: ColoredBox(
                  color: background,
                  child: settings.mode == ReadingMode.webtoon
                      ? WebtoonViewport(
                          active: _active,
                          key: ValueKey(
                            'webtoon-${widget.reader.manifest.revision}',
                          ),
                          reader: widget.reader,
                          settings: settings,
                          locator: _locator,
                          onPosition: _position,
                          onStart: widget.onStart,
                          onEnd: widget.onEnd,
                        )
                      : PagedViewport(
                          active: _active,
                          key: _pagedKey,
                          turns: _pagedTurns,
                          reader: widget.reader,
                          background: background,
                          settings: settings,
                          locator: _locator,
                          layout: _pagedLayout!,
                          onPosition: _position,
                          onEnd: widget.onEnd,
                          onStart: widget.onStart,
                        ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ValueListenableBuilder<bool>(
                  valueListenable: _controls,
                  builder: (context, visible, _) => !visible
                      ? const SizedBox.shrink()
                      : ValueListenableBuilder<ReaderLocator>(
                          valueListenable: _controlPosition,
                          builder: (context, position, _) {
                            final pages = isWebtoon
                                ? [position.pageIndex]
                                : _pagedLayout!.pagesFor(position.pageIndex);
                            final hasPrevious = isWebtoon
                                ? position.pageIndex > 0
                                : _pagedLayout!.groupFor(position.pageIndex) >
                                      0;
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
                                    ValueListenableBuilder<bool>(
                                      valueListenable: _progress.failed,
                                      builder: (context, failed, _) => failed
                                          ? const LText(
                                              'Reading position could not be saved.',
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                    ReaderProgressLine(
                                      position: pageShortLabel(
                                        AppStrings.of(context),
                                        pages.first,
                                        count,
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
                                      onPrevious:
                                          hasPrevious || widget.onStart != null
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
                                              widget.onToggleSpreadOffset !=
                                                  null
                                          ? IconButton(
                                              key: const Key(
                                                'reader-spread-offset',
                                              ),
                                              tooltip: context.tr(
                                                settings.spreadOffset
                                                    ? 'Pair pages from the first page'
                                                    : 'Shift page pairing by one',
                                              ),
                                              isSelected: settings.spreadOffset,
                                              onPressed:
                                                  widget.onToggleSpreadOffset,
                                              icon: SpreadPairingIcon(
                                                shifted: settings.spreadOffset,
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
              ),
            ],
          ),
        );
      },
    );
  }
}
