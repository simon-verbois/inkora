import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../domain/content_key.dart';

/// Identity of one prepared curl sheet: the decoded page, the display effects
/// and the target size that produced it. Value equality lets a later turn reuse
/// a sheet while its decoded image is still cached.
@immutable
final class ReaderCurlTextureKey {
  const ReaderCurlTextureKey({
    required this.content,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.sampling,
    required this.filter,
    required this.invertColors,
    required this.strength,
    required this.sourceVisible,
    required this.width,
    required this.height,
  });

  final ContentKey content;
  final int sourceWidth;
  final int sourceHeight;
  final ui.FilterQuality sampling;
  final ui.ColorFilter? filter;
  final bool invertColors;
  final int strength;
  final ui.Rect sourceVisible;
  final int width;
  final int height;

  @override
  bool operator ==(Object other) =>
      other is ReaderCurlTextureKey &&
      content == other.content &&
      sourceWidth == other.sourceWidth &&
      sourceHeight == other.sourceHeight &&
      sampling == other.sampling &&
      filter == other.filter &&
      invertColors == other.invertColors &&
      strength == other.strength &&
      sourceVisible == other.sourceVisible &&
      width == other.width &&
      height == other.height;

  @override
  int get hashCode => Object.hash(
    content,
    sourceWidth,
    sourceHeight,
    sampling,
    filter,
    invertColors,
    strength,
    sourceVisible,
    width,
    height,
  );
}

/// Bounded LRU of prepared curl sheets. A texture is a transient GPU resource,
/// so re-running the enhancement shader on every turn is wasteful; keeping a
/// few sheets avoids that while staying independent from the decoded image
/// cache and its 48 MiB budget.
final class ReaderCurlTextureCache {
  ReaderCurlTextureCache._();

  /// Bounded separately from [ImageCache]; four device-sized sheets fit.
  static const maximumBytes = 32 * 1024 * 1024;
  static final _entries = <ReaderCurlTextureKey, ui.Image>{};
  static final _order = <ReaderCurlTextureKey>[];
  static int _bytes = 0;

  /// Returns the cached sheet without transferring ownership; callers clone it.
  static ui.Image? acquire(ReaderCurlTextureKey key) {
    final image = _entries[key];
    if (image == null) return null;
    _order
      ..removeWhere((candidate) => candidate == key)
      ..add(key);
    return image;
  }

  /// Stores [image] under [key]; the cache owns it until eviction.
  static void store(ReaderCurlTextureKey key, ui.Image image) {
    final previous = _entries.remove(key);
    _order.removeWhere((candidate) => candidate == key);
    if (previous != null) {
      _bytes -= _size(previous);
      previous.dispose();
    }
    _entries[key] = image;
    _order.add(key);
    _bytes += _size(image);
    while (_bytes > maximumBytes && _order.length > 1) {
      final oldest = _order.removeAt(0);
      final evicted = _entries.remove(oldest);
      if (evicted != null) {
        _bytes -= _size(evicted);
        evicted.dispose();
      }
    }
  }

  static void invalidate(ContentKey content) =>
      _retain((key) => key.content != content);

  static void retainRevision(String account, String book, String revision) =>
      _retain(
        (key) =>
            key.content.accountId != account ||
            key.content.bookId != book ||
            key.content.revision == revision,
      );

  static void clearAccount(String account) =>
      _retain((key) => key.content.accountId != account);

  static void clear() {
    for (final image in _entries.values) {
      image.dispose();
    }
    _entries.clear();
    _order.clear();
    _bytes = 0;
  }

  @visibleForTesting
  static List<ReaderCurlTextureKey> get keys => List.unmodifiable(_order);

  @visibleForTesting
  static int get bytes => _bytes;

  static void _retain(bool Function(ReaderCurlTextureKey key) keep) {
    final removed = <ReaderCurlTextureKey>{};
    _entries.removeWhere((key, image) {
      if (keep(key)) return false;
      removed.add(key);
      _bytes -= _size(image);
      image.dispose();
      return true;
    });
    _order.removeWhere(removed.contains);
  }

  static int _size(ui.Image image) => image.width * image.height * 4;
}
