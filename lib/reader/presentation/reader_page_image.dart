import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_strings.dart';
import '../../app/theme/inkora_theme.dart';
import '../../app/widgets/image_enhancement.dart';
import '../../core/errors/failure_kind.dart';
import '../data/page_network_gate.dart';
import '../data/prefetch_session.dart';
import '../domain/content_key.dart';
import '../domain/page_content_bounds.dart';
import '../domain/page_source.dart';
import '../domain/reader_manifest.dart';
import '../domain/reader_telemetry.dart';
import '../domain/reader_trace.dart';
import '../domain/reading_settings.dart';
import 'reader_content_bounds.dart';
import 'reader_image_effects.dart';
import 'reader_image_provider.dart';
import 'reader_paint_probe.dart';

/// Zoomed pages get their own decoded allowance (per visible page), so a
/// pinch re-decode never borrows from the normal reading budget.
const zoomDecodeBudget = 16 * 1024 * 1024;

/// Pinch scale buckets: a re-decode happens only when crossing a step.
double zoomDecodeStep(double scale) =>
    scale < 1.5 ? 1 : math.min(4, scale.roundToDouble());

/// Default decoded-page allowance, also the floor of [pagedDecodeBudget].
const defaultDecodeBudget = 8 * 1024 * 1024;

/// The decoded allowance for a paged slot of [physicalWidth] x
/// [physicalHeight] device pixels: one RGBA bitmap of the slot, between the
/// default 8 MiB and 16 MiB. Large or dense screens (tablets) therefore keep a
/// page at native slot resolution instead of decoding it smaller and letting
/// the GPU enlarge it again, while three pages still fit the 48 MiB image
/// cache that backs prefetch warming. The warmer must call this with the same
/// slot so both request the same decode key.
int pagedDecodeBudget(double physicalWidth, double physicalHeight) =>
    (physicalWidth * physicalHeight * 4)
        .clamp(defaultDecodeBudget, 2 * defaultDecodeBudget)
        .floor();

/// The codec receives bounded dimensions even for extremely tall source pages.
({int width, int height}) readerDecodeSize(
  PageDimensions page,
  double physicalWidth, {
  int budgetBytes = defaultDecodeBudget,
  double maximumWidth = 2048,
}) {
  final width = math.min(
    page.width.toDouble(),
    math.min(physicalWidth, maximumWidth),
  );
  final height = width / page.aspectRatio;
  final scale = math.min(
    math.min(1.0, 8192 / height),
    math.sqrt(budgetBytes / (width * height * 4)),
  );
  return (
    width: math.max(1, (width * scale).floor()),
    height: math.max(1, (height * scale).floor()),
  );
}

class ReaderPageImage extends StatefulWidget {
  const ReaderPageImage({
    required this.manifest,
    required this.index,
    required this.source,
    this.fit = ReadingFit.page,
    this.decodeBudget,
    this.visible = true,
    this.prefetch,
    this.telemetry,
    this.zoom = 1,
    this.edgeToEdge = false,
    this.imageQuality = const {},
    this.deepenBlacks = false,
    this.contentBounds = PageContentBounds.full,
    this.onContentBounds,
    super.key,
  });
  final ReaderManifest manifest;
  final int index;
  final PageSource source;
  final ReadingFit fit;

  /// Decoded allowance; null derives it from the slot ([pagedDecodeBudget]).
  final int? decodeBudget;
  final bool visible;
  final PrefetchSession? prefetch;
  final ReaderTelemetry? telemetry;

  /// Settled pinch step (see [zoomDecodeStep]); above 1 the page re-decodes
  /// at zoomed resolution within [zoomDecodeBudget], capped by the source.
  final double zoom;

  /// The caller already fitted the source ratio (spread slots/webtoon strips).
  /// Fill that slot to avoid letterboxing from rounded codec dimensions.
  final bool edgeToEdge;
  final Map<RasterFormat, RasterQuality> imageQuality;
  final bool deepenBlacks;
  final PageContentBounds contentBounds;
  final void Function(ContentKey key, PageContentBounds bounds)?
  onContentBounds;
  @override
  State<ReaderPageImage> createState() => _ReaderPageImageState();
}

class _ReaderPageImageState extends State<ReaderPageImage> {
  CancellationController? _cancellation;
  late Future<EncodedPage> _page;
  final _intent = Stopwatch();
  bool _presented = false;
  bool _placeholder = false;
  bool _hasFrame = false;
  int _boundsGeneration = 0;
  int _boundsResumeEpoch = 0;

  Future<void> _prepareBounds() async {
    final generation = ++_boundsGeneration;
    _boundsResumeEpoch = ReaderContentBounds.cache.resumeEpoch;
    if (widget.fit != ReadingFit.content || widget.onContentBounds == null) {
      return;
    }
    try {
      final page = await _page;
      if (!mounted || generation != _boundsGeneration) return;
      final bounds = await ReaderContentBounds.cache.request(
        page,
        visible: widget.visible,
        cancellation: _cancellation!,
      );
      if (mounted && generation == _boundsGeneration) {
        widget.onContentBounds?.call(page.key, bounds);
      }
    } catch (_) {
      /* Optional detection keeps the original fit on failure. */
    }
  }

  @override
  void initState() {
    super.initState();
    ReaderTrace.sink?.call('mount', widget.index, {'visible': widget.visible});
    _load();
  }

  @override
  void didUpdateWidget(ReaderPageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.zoom > 1 && widget.zoom != oldWidget.zoom) _releaseZoom();
    if (oldWidget.visible != widget.visible) {
      ReaderTrace.sink?.call('visibility', widget.index, {
        'visible': widget.visible,
        'hasFrame': _hasFrame,
      });
    }
    if (!oldWidget.visible && widget.visible) {
      widget.prefetch?.foreground(widget.manifest.key(widget.index));
      _intent.reset();
      _intent.start();
      _presented = false;
      _placeholder = false;
      // Promote pending acquisition through the shared source. A decoded page
      // keeps its existing future and frame when it enters the screen.
      if (!_hasFrame && widget.source is PrioritizedPageSource) {
        // The FutureBuilder retains already acquired bytes while foreground
        // promotion retries underestimated speculative byte reservations.
        _page = widget.source.read(
          widget.manifest.key(widget.index),
          cancellation: _cancellation!,
        );
      }
    }
    if (oldWidget.source != widget.source ||
        oldWidget.manifest.key(oldWidget.index) !=
            widget.manifest.key(widget.index)) {
      _load();
    } else if (_boundsResumeEpoch != ReaderContentBounds.cache.resumeEpoch ||
        oldWidget.fit != widget.fit ||
        (!oldWidget.visible && widget.visible)) {
      unawaited(_prepareBounds());
    }
  }

  void _load() {
    _intent.reset();
    _intent.start();
    _presented = false;
    _placeholder = false;
    _hasFrame = false;
    if (widget.visible) {
      widget.prefetch?.foreground(widget.manifest.key(widget.index));
    }
    _cancellation?.cancel();
    final cancellation = CancellationController();
    _cancellation = cancellation;
    final warm = widget.prefetch?.memory.get(widget.manifest.key(widget.index));
    _page = warm != null
        ? SynchronousFuture(warm)
        : !widget.visible && widget.source is PrioritizedPageSource
        ? (widget.source as PrioritizedPageSource).readAhead(
            widget.manifest.key(widget.index),
            cancellation: cancellation,
            request: PageRequest(
              priority: PagePriority.lookahead,
              maximumBytes: widget.manifest.pages[widget.index].sizeBytes == 0
                  ? 32 * 1024 * 1024
                  : math.min(
                      32 * 1024 * 1024,
                      widget.manifest.pages[widget.index].sizeBytes * 5 ~/ 4 +
                          65536,
                    ),
            ),
          )
        : widget.source.read(
            widget.manifest.key(widget.index),
            cancellation: cancellation,
          );
    unawaited(_prepareBounds());
  }

  Future<void> _retryInvalidImage() async {
    ReaderDecodedCache.invalidate(widget.manifest.key(widget.index));
    if (widget.source case final InvalidatablePageSource source) {
      try {
        await source.invalidate(widget.manifest.key(widget.index));
      } catch (_) {
        /* Retry remains available with an unavailable cache. */
      }
    }
    if (mounted) setState(_load);
  }

  /// Offscreen (cache-extent) pages keep no indeterminate animation ticking;
  /// the spinner appears once the page is visible.
  Widget get _loading => widget.visible
      ? Center(
          child: CircularProgressIndicator(
            semanticsLabel: context.tr("Loading page"),
          ),
        )
      : const SizedBox.expand();

  /// The zoomed decode is transient: evict it once the zoom step changes.
  ReaderImageKey? _zoomKey;
  void _releaseZoom() {
    final key = _zoomKey;
    _zoomKey = null;
    if (key != null) {
      // After the next frame, when the replacement image is already shown.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => ReaderDecodedCache.evict(key),
      );
    }
  }

  @override
  void dispose() {
    ReaderTrace.sink?.call('unmount', widget.index, {'hasFrame': _hasFrame});
    _releaseZoom();
    _cancellation?.cancel();
    _boundsGeneration++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final page = widget.manifest.pages[widget.index];
      final zoomed = widget.zoom > 1;
      final pixelRatio = MediaQuery.devicePixelRatioOf(context);
      final budget =
          widget.decodeBudget ??
          (constraints.hasBoundedWidth && constraints.hasBoundedHeight
              ? pagedDecodeBudget(
                  constraints.maxWidth * pixelRatio,
                  constraints.maxHeight * pixelRatio,
                )
              : defaultDecodeBudget);
      final decode = readerDecodeSize(
        page,
        constraints.maxWidth /
            widget.contentBounds.width *
            pixelRatio *
            widget.zoom,
        budgetBytes: zoomed ? zoomDecodeBudget : budget,
        maximumWidth: zoomed ? 4096 : 2048,
      );
      return FutureBuilder<EncodedPage>(
        // Acquisition priority changes must keep the decoding Image mounted.
        // Account/revision/source changes still clear its old frame.
        key: ValueKey((widget.source, widget.manifest.key(widget.index))),
        future: _page,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            final error = snapshot.error;
            ReaderTrace.sink?.call('widget-error', widget.index, {
              'kind': error is ReaderFailure ? error.kind.name : 'unknown',
            });
            final text = error is ReaderFailure
                ? error.message
                : 'Unable to load this page.';
            if (error is ReaderFailure && error.kind == FailureKind.cancelled) {
              return const SizedBox.shrink();
            }
            return Center(
              child: ColoredBox(
                color: InkoraColors.of(context).scrim,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        LText(
                          text,
                          style: TextStyle(
                            color: InkoraColors.of(context).onScrim,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        TextButton(
                          onPressed: () => setState(_load),
                          child: const LText('Retry page'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }
          if (!snapshot.hasData) {
            _placeholder = true;
            return _loading;
          }
          ReaderTrace.sink?.call('widget-bytes', widget.index, {
            'bytes': snapshot.data!.bytes.length,
          });
          final provider = ReaderImageProvider(
            snapshot.data!,
            decode.width,
            decode.height,
            onDecoded: (duration) {
              widget.prefetch?.policy.network.observeDecode(duration);
              widget.telemetry?.decoded(duration);
            },
          );
          if (zoomed) _zoomKey = provider.imageKey;
          final quality =
              widget.imageQuality[RasterFormat.fromMediaType(
                snapshot.data!.mediaType,
              )] ??
              const RasterQuality();
          final image = Semantics(
            image: true,
            label: context.tr('Page {0}', [widget.index + 1]),
            child: Image(
              excludeFromSemantics: true,
              filterQuality: samplingQuality(quality.sampling),
              image: provider,
              key: ValueKey('page-image-${widget.index}'),
              frameBuilder: (context, child, frame, synchronous) {
                if (frame == null) {
                  if (_hasFrame) return child;
                  if (widget.visible) _placeholder = true;
                  return _loading;
                }
                if (!_hasFrame) {
                  ReaderTrace.sink?.call('widget-frame', widget.index, {
                    'synchronous': synchronous,
                  });
                }
                _hasFrame = true;
                if (widget.visible && !_presented) {
                  _presented = true;
                  final intent = _page;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && identical(intent, _page)) {
                      ReaderTrace.sink?.call(
                        'frame-callback',
                        widget.index,
                        {},
                      );
                      widget.telemetry?.presented(
                        widget.manifest.key(widget.index),
                        _intent.elapsed,
                        hadPlaceholder: _placeholder && !synchronous,
                      );
                    }
                  });
                }
                final raw = child as RawImage;
                final transform = visualColorTransform(
                  quality.filter,
                  deepenBlacks: widget.deepenBlacks,
                );
                final enhanced = EnhancedRawImage(
                  raw: raw,
                  fallback: transform == null
                      ? raw
                      : ReaderFilteredImage(raw: raw, filter: transform.filter),
                  colorTransform: transform,
                );
                return ReaderTrace.sink == null
                    ? enhanced
                    : ReaderPaintProbe(
                        page: widget.index,
                        image: raw.image,
                        child: enhanced,
                      );
              },
              fit: widget.edgeToEdge || widget.fit == ReadingFit.width
                  ? BoxFit.fill
                  : BoxFit.contain,
              width: constraints.maxWidth,
              height: constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : null,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => Center(
                child: TextButton(
                  onPressed: _retryInvalidImage,
                  child: const LText('Invalid image — retry page'),
                ),
              ),
            ),
          );
          final crop = widget.contentBounds;
          if (!crop.cropped) return image;
          // A rectangular clip needs no offscreen compositing layer. The
          // source image/filters retain their usual decoded identity.
          return ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: constraints.maxWidth / crop.width,
              maxWidth: constraints.maxWidth / crop.width,
              minHeight: constraints.maxHeight / crop.height,
              maxHeight: constraints.maxHeight / crop.height,
              child: Transform.translate(
                offset: Offset(
                  -crop.left * constraints.maxWidth / crop.width,
                  -crop.top * constraints.maxHeight / crop.height,
                ),
                child: SizedBox(
                  width: constraints.maxWidth / crop.width,
                  height: constraints.maxHeight / crop.height,
                  child: image,
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
