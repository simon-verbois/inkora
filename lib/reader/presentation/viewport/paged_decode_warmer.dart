import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../data/prefetch_session.dart';
import '../../domain/content_key.dart';
import '../../domain/page_content_bounds.dart';
import '../../domain/paged_layout.dart';
import '../../domain/reading_settings.dart';
import '../reader_content_bounds.dart';
import '../reader_image_provider.dart';
import '../reader_page_image.dart';

/// Spreads decoded ahead of the current one in the reading direction.
const pagedDecodeAhead = 3;

/// Decodes the next spreads ahead (nearest first) so fast consecutive swipes
/// land on ready images; the adjacent spreads are also mounted by the
/// PageView. One speculative codec at a time; bytes are awaited from the
/// encoded prefetch, and results from a stale generation are evicted.
final class PagedDecodeWarmer {
  PagedDecodeWarmer({required this.precache, required this.canContinue});

  /// Decodes one provider into the image cache.
  final Future<void> Function(ImageProvider provider) precache;

  /// False while the reader is unmounted or inactive.
  final bool Function() canContinue;

  StreamSubscription<ContentKey>? _subscription;
  VoidCallback? _resume;
  bool _decoding = false;
  int _generation = 0;
  Object? _last;

  /// Starts warming around [pageIndex]; repeated identical requests are free.
  void warm({
    required PrefetchSession session,
    required PagedLayout layout,
    required int pageIndex,
    required ReadingSettings settings,
    required double width,
    required double height,
    required double pixelRatio,
  }) {
    final group = layout.pagesFor(pageIndex);
    final target = (
      session,
      group.first,
      layout.offset,
      layout.doublePages,
      width,
      height,
      pixelRatio,
      settings.spacing,
      settings.fit,
      session.policy.direction,
    );
    if (_last == target) return;
    stop();
    _last = target;
    final generation = _generation;
    final manifest = session.manifest;
    final current = layout.groupFor(pageIndex);
    final step = session.policy.direction;
    final targets = {
      for (var distance = 1; distance <= pagedDecodeAhead; distance++)
        if (current + step * distance >= 0 &&
            current + step * distance < layout.groups.length)
          for (final page in layout.groups[current + step * distance])
            manifest.key(page): current + step * distance,
    };
    if (targets.isEmpty) return;

    Future<void> warmNext() async {
      if (!canContinue() || generation != _generation || _decoding) return;
      final key = targets.keys.where(session.memory.contains).firstOrNull;
      if (key == null) return;
      final bytes = session.memory.get(key)!;
      final groupIndex = targets.remove(key)!;
      final pageIndex = key.pageIndex;
      final groupPages = layout.groups[groupIndex];
      final crops = [
        for (final index in groupPages)
          settings.fit == ReadingFit.content
              ? ReaderContentBounds.cache.peek(manifest.key(index)) ??
                    PageContentBounds.full
              : PageContentBounds.full,
      ];
      final geometry = SpreadGeometry(
        [
          for (var slot = 0; slot < groupPages.length; slot++)
            crops[slot].dimensionsFor(manifest.pages[groupPages[slot]]),
        ],
        width,
        height,
        spacing: settings.spacing,
        fitWidth: settings.fit == ReadingFit.width,
      );
      // Same decode size/key as the mounted ReaderPageImage will request.
      final size = readerDecodeSize(
        manifest.pages[pageIndex],
        geometry.widths[groupPages.indexOf(pageIndex)] *
            pixelRatio /
            crops[groupPages.indexOf(pageIndex)].width,
        budgetBytes: pagedDecodeBudget(
          geometry.widths[groupPages.indexOf(pageIndex)] * pixelRatio,
          geometry.height * pixelRatio,
        ),
      );
      final provider = ReaderImageProvider(
        bytes,
        size.width,
        size.height,
        onDecoded: session.policy.network.observeDecode,
      );
      _decoding = true;
      try {
        await precache(provider);
      } finally {
        _decoding = false;
        if (generation != _generation) {
          ReaderDecodedCache.evict(provider.imageKey);
        } else if (targets.isEmpty) {
          unawaited(_subscription?.cancel());
          _subscription = null;
          _resume = null;
        }
        _resume?.call();
      }
    }

    _resume = () => unawaited(warmNext());
    _subscription = session.memory.insertions.listen((key) {
      if (targets.containsKey(key)) unawaited(warmNext());
    });
    _resume!();
  }

  /// Cancels warming; an in-flight decode is evicted when it completes.
  void stop() {
    unawaited(_subscription?.cancel());
    _subscription = null;
    _resume = null;
    _generation++;
    _last = null;
  }
}
