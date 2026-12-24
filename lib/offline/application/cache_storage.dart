import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/directory_usage.dart';
import '../../features/library/application/cover_providers.dart';
import '../../features/library/application/website_icon_providers.dart';
import '../../reader/application/reader_providers.dart';
import '../../reader/presentation/reader_content_bounds.dart';
import 'offline_providers.dart';

/// On-disk bytes of the evictable caches: reader pages, and covers together
/// with website icons. Downloads, progress and settings are not included.
typedef CacheUsage = ({int pages, int covers});

/// Memoized per open settings page; recomputed only after a clear. The walks
/// run on a worker isolate and the page total is one SQL aggregate.
final cacheUsageProvider = FutureProvider.autoDispose<CacheUsage>(
  // A failed size walk is shown as unknown; it is not retried in the
  // background (the next page visit recomputes it).
  retry: (_, _) => null,
  (ref) async {
    final assets = await ref.watch(readerAssetStoreProvider);
    final covers = await ref.watch(coverCacheDirectoryProvider);
    final icons = await ref.watch(websiteIconCacheDirectoryProvider);
    final (pages, coverBytes, iconBytes) = await (
      assets.cacheBytes(),
      directoryBytes(covers.path),
      directoryBytes(icons.path),
    ).wait;
    return (pages: pages, covers: coverBytes + iconBytes);
  },
);

/// Empties the evictable caches and returns the bytes freed on disk: reader
/// pages, covers and website icons, plus their in-memory copies (encoded page
/// buffers, decoded images, content-fit rectangles). Never touches downloads,
/// reading progress, the progress outbox or settings. A page an open reader is
/// using stays until it closes.
Future<int> clearAppCaches(ProviderContainer container) async {
  final assets = await container.read(readerAssetStoreProvider);
  var freed = await assets.clearCache();
  // The cover repository serializes its own writes; without one (no active
  // account) the shared directory is cleared directly.
  // ignore: deprecated_member_use, riverpod 3.5.0 deprecates `exists` before shipping `provider.exist`.
  final repository = container.exists(coverRepositoryProvider)
      ? await container.read(coverRepositoryProvider.future)
      : null;
  if (repository != null) {
    freed += await repository.clearDisk();
  } else {
    freed += await clearDirectory(
      (await container.read(coverCacheDirectoryProvider)).path,
    );
  }
  freed += await clearDirectory(
    (await container.read(websiteIconCacheDirectoryProvider)).path,
  );
  // Drop the in-memory memo of icons already read; they refetch lazily.
  container
    ..invalidate(websiteIconProvider)
    ..invalidate(websiteIconRepositoryProvider);
  // Memory copies refill from the network or the disk tier.
  ReaderContentBounds.cache.clear();
  // ignore: deprecated_member_use, riverpod 3.5.0 deprecates `exists` before shipping `provider.exist`.
  if (container.exists(readerRepositoryProvider)) {
    container.read(readerRepositoryProvider).asData?.value?.memory.clear();
  }
  PaintingBinding.instance.imageCache.clear();
  container
    ..invalidate(cacheUsageProvider)
    ..invalidate(downloadStorageProvider);
  return freed;
}
