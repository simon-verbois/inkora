import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Recognises a deliberate drag past either end of a scrollable reader.
///
/// Only a drag that *starts* at an edge counts: landing on the last or first
/// page, or a ballistic bounce off it, never leaves the volume. The drag must
/// then pull beyond the edge by [threshold] before release.
final class EdgeDrag {
  EdgeDrag({
    required this.enabled,
    required this.atStart,
    required this.atEnd,
    this.onStart,
    this.onEnd,
  });

  /// False while the content is zoomed: the drag then pans, not turns.
  final bool Function() enabled;

  /// Whether the visible position is the first/last one of the volume.
  final bool Function() atStart, atEnd;
  final VoidCallback? onStart, onEnd;

  bool _armedStart = false, _armedEnd = false;
  double _pulledStart = 0, _pulledEnd = 0;

  static double threshold(ScrollMetrics metrics) =>
      math.min(80, metrics.viewportDimension * .15);

  /// Pass to a [NotificationListener]; never consumes the notification.
  bool handle(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    final metrics = notification.metrics;
    if (notification is ScrollStartNotification) {
      final drag = notification.dragDetails != null && enabled();
      _armedEnd = drag && onEnd != null && metrics.extentAfter == 0 && atEnd();
      _armedStart =
          drag && onStart != null && metrics.extentBefore == 0 && atStart();
      _pulledStart = _pulledEnd = 0;
    } else if (!_armedStart && !_armedEnd) {
      return false;
    } else if (notification is OverscrollNotification &&
        notification.dragDetails != null) {
      if (notification.overscroll > 0) {
        _pulledEnd = math.max(0, _pulledEnd + notification.overscroll);
      } else {
        _pulledStart = math.max(0, _pulledStart - notification.overscroll);
      }
    } else if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      // Bouncing physics move the position itself past the extent.
      _pulledEnd = math.max(0, metrics.pixels - metrics.maxScrollExtent);
      _pulledStart = math.max(0, metrics.minScrollExtent - metrics.pixels);
    } else if (notification is ScrollEndNotification) {
      final end = _armedEnd && _pulledEnd >= threshold(metrics);
      final start = _armedStart && _pulledStart >= threshold(metrics);
      _armedStart = _armedEnd = false;
      if (!enabled()) return false;
      if (end) {
        onEnd!();
      } else if (start) {
        onStart!();
      }
    }
    return false;
  }
}
