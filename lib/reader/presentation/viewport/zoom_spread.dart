import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/reader_repository.dart';
import '../../domain/content_key.dart';
import '../../domain/page_content_bounds.dart';
import '../../domain/paged_layout.dart';
import '../../domain/reading_settings.dart';
import '../reader_content_bounds.dart';
import '../reader_page_image.dart';

/// Lets the reader shell zoom the visible spread (double tap). The visible
/// [ZoomSpread] registers itself; neighbouring mounted spreads never do.
final class ZoomHandle {
  void Function(Offset focal)? _toggle;

  /// Zooms the visible spread in around [focal] (spread coordinates), or back
  /// to fit when it is already zoomed. Ignored while no spread is visible.
  void toggle(Offset focal) => _toggle?.call(focal);
}

/// One spread of the paged reader: zoomable, content-cropped pages.
class ZoomSpread extends StatefulWidget {
  const ZoomSpread({
    required this.reader,
    required this.imageQuality,
    required this.deepenBlacks,
    required this.indexes,
    required this.spacing,
    required this.reverse,
    required this.fit,
    required this.onZoom,
    required this.visible,
    required this.direction,
    required this.onSwipe,
    required this.onCurlDrag,
    required this.onCurlEnd,
    required this.onCurlCancel,
    this.zoomHandle,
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
  final ZoomHandle? zoomHandle;

  /// Magnification of a double tap; pinch still reaches 4x.
  static const doubleTapScale = 2.5;
  @override
  State<ZoomSpread> createState() => _ZoomSpreadState();
}

class _ZoomSpreadState extends State<ZoomSpread>
    with SingleTickerProviderStateMixin {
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

  late final AnimationController _zoomMotion = AnimationController(vsync: this)
    ..addListener(_zoomFrame);
  Matrix4Tween? _tween;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_zoom);
    _register();
  }

  void _register() {
    final handle = widget.zoomHandle;
    if (handle != null && widget.visible) handle._toggle = _toggleZoom;
  }

  void _unregister(ZoomHandle? handle) {
    if (handle != null && handle._toggle == _toggleZoom) handle._toggle = null;
  }

  @override
  void didUpdateWidget(ZoomSpread oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.zoomHandle, widget.zoomHandle) ||
        oldWidget.visible != widget.visible) {
      _unregister(oldWidget.zoomHandle);
      _register();
    }
  }

  /// Double tap: animate to [ZoomSpread.doubleTapScale] around [focal], or
  /// back to fit. One short controller run, no per-frame widget work.
  void _toggleZoom(Offset focal) {
    final size = _viewportSize;
    if (!mounted || size == null || size.isEmpty) return;
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    const scale = ZoomSpread.doubleTapScale;
    final x = focal.dx.clamp(0.0, size.width);
    final y = focal.dy.clamp(0.0, size.height);
    final target = zoomed
        ? Matrix4.identity()
        : Matrix4(
            scale,
            0,
            0,
            0, //
            0,
            scale,
            0,
            0, //
            0,
            0,
            1,
            0, //
            x * (1 - scale),
            y * (1 - scale),
            0,
            1,
          );
    final from = _transform.value.clone();
    _zoomMotion.stop();
    if (MediaQuery.disableAnimationsOf(context)) {
      _transform.value = target;
      _settleZoom();
      return;
    }
    _tween = Matrix4Tween(begin: from, end: target);
    _zoomMotion.value = 0;
    unawaited(
      _zoomMotion
          .animateTo(1, duration: const Duration(milliseconds: 180))
          .whenComplete(() {
            if (mounted) _settleZoom();
          }),
    );
  }

  void _zoomFrame() {
    final tween = _tween;
    if (tween != null) {
      _transform.value = tween.transform(
        Curves.easeOutCubic.transform(_zoomMotion.value),
      );
    }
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
    _unregister(widget.zoomHandle);
    _zoomMotion.dispose();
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
            _zoomMotion.stop();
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
          // Taps are observed by the reader's ReaderTapDetector around the page.
          child: SizedBox.expand(
            child: widget.fit == ReadingFit.width
                ? SingleChildScrollView(child: spread)
                : Center(child: spread),
          ),
        ),
      );
    },
  );
}
