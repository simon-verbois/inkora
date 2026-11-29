import 'dart:math' as math;
import 'dart:typed_data';

import 'reader_manifest.dart';

/// Normalized source coordinates. Metadata only: never owns image pixels.
final class PageContentBounds {
  const PageContentBounds(this.left, this.top, this.right, this.bottom);
  static const full = PageContentBounds(0, 0, 1, 1);
  final double left, top, right, bottom;
  double get width => right - left;
  double get height => bottom - top;
  bool get cropped => this != full;
  PageDimensions dimensionsFor(PageDimensions source) => !cropped
      ? source
      : PageDimensions(
          math.max(1, (source.width * width).round()),
          math.max(1, (source.height * height).round()),
          sizeBytes: source.sizeBytes,
        );
  @override
  bool operator ==(Object other) =>
      other is PageContentBounds &&
      left == other.left &&
      top == other.top &&
      right == other.right &&
      bottom == other.bottom;
  @override
  int get hashCode => Object.hash(left, top, right, bottom);
}

/// Conservative white-paper detection on a bounded thumbnail. Compact marks
/// separated from the drawing in the top or bottom margin can be page numbers.
PageContentBounds detectPageContentBounds(
  Uint8List rgba,
  int width,
  int height,
) {
  if (width < 1 ||
      height < 1 ||
      width * height > 256 * 256 ||
      rgba.length != width * height * 4) {
    throw ArgumentError('Expected bounded RGBA thumbnail');
  }
  var left = width, top = height, right = -1, bottom = -1;
  final rowLeft = Int32List(height);
  final rowRight = Int32List(height);
  for (var y = 0; y < height; y++) {
    var first = width, last = -1;
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      final alpha = rgba[i + 3];
      // Composite transparency against paper; transparent padding is blank.
      if (255 - (255 - rgba[i]) * alpha ~/ 255 >= 248 &&
          255 - (255 - rgba[i + 1]) * alpha ~/ 255 >= 248 &&
          255 - (255 - rgba[i + 2]) * alpha ~/ 255 >= 248) {
        continue;
      }
      if (first == width) first = x;
      last = x;
    }
    rowLeft[y] = first;
    rowRight[y] = last;
    if (last < 0) continue;
    left = math.min(left, first);
    top = math.min(top, y);
    right = math.max(right, last);
    bottom = y;
  }
  // Blank/title-only pages and uncertain detections retain their original fit.
  if (right < left ||
      (right - left + 1) < width * .5 ||
      (bottom - top + 1) < height * .5) {
    return PageContentBounds.full;
  }
  final contentTop = _pastPageNumber(rowLeft, rowRight, width, top, 1);
  final contentBottom = _pastPageNumber(rowLeft, rowRight, width, bottom, -1);
  if ((contentTop != top || contentBottom != bottom) &&
      contentBottom - contentTop + 1 >= height * .65) {
    var contentLeft = width, contentRight = -1;
    for (var y = contentTop; y <= contentBottom; y++) {
      contentLeft = math.min(contentLeft, rowLeft[y]);
      contentRight = math.max(contentRight, rowRight[y]);
    }
    // Keep the original ink bounds when too little artwork remains.
    if (contentRight - contentLeft + 1 >= width * .6) {
      left = contentLeft;
      right = contentRight;
      top = contentTop;
      bottom = contentBottom;
    }
  }
  final padX = math.max(2 / width, .015), padY = math.max(2 / height, .015);
  var l = (left / width - padX).clamp(0.0, .2);
  var t = (top / height - padY).clamp(0.0, .2);
  var r = ((right + 1) / width + padX).clamp(.8, 1.0);
  var b = ((bottom + 1) / height + padY).clamp(.8, 1.0);
  if (1 - (r - l) < .025) {
    l = 0;
    r = 1;
  }
  if (1 - (b - t) < .025) {
    t = 0;
    b = 1;
  }
  return PageContentBounds(l, t, r, b);
}

int _pastPageNumber(
  Int32List rowLeft,
  Int32List rowRight,
  int width,
  int edge,
  int step,
) {
  final height = rowRight.length;
  final margin = (height * .12).floor();
  final maxNumberHeight = (height * .025).floor();
  var y = edge;
  var left = width, right = -1;
  // Require a short band of ink entirely within the outer vertical margin.
  while (y >= 0 && y < height && rowRight[y] >= 0) {
    final distanceFromEdge = step == 1 ? y : height - 1 - y;
    if (distanceFromEdge >= margin || (y - edge).abs() >= maxNumberHeight) {
      return edge;
    }
    left = math.min(left, rowLeft[y]);
    right = math.max(right, rowRight[y]);
    y += step;
  }
  final numberWidth = right - left + 1;
  if ((y - edge).abs() < 2 || numberWidth < 2 || numberWidth > width * .08) {
    return edge;
  }

  final gapStart = y;
  while (y >= 0 && y < height && rowRight[y] < 0) {
    y += step;
  }
  // A page-wide blank gap separates the candidate from panels and nearby text.
  final minGap = math.max(3, (height * .015).ceil());
  return y >= 0 && y < height && (y - gapStart).abs() >= minGap ? y : edge;
}
