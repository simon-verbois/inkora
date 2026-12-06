// Flutter 3.47 (the pinned toolchain) does not re-export `ScrollCacheExtent`
// from `material_ui`, while Flutter 3.50 does. Import it here only.
// ignore_for_file: unnecessary_import, unnecessary_ignore
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

/// Keeps one viewport of rows built ahead of the visible area.
const ScrollCacheExtent cacheOneViewport = ScrollCacheExtent.viewport(1);

/// Builds nothing beyond the viewport.
const ScrollCacheExtent cacheNone = ScrollCacheExtent.pixels(0);

/// Builds [pixels] logical pixels beyond the viewport.
ScrollCacheExtent cachePixels(double pixels) =>
    ScrollCacheExtent.pixels(pixels);
