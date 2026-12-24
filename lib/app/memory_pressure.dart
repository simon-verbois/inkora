import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/diagnostics/diagnostic_log.dart';
import '../features/library/application/cover_providers.dart';
import '../offline/application/offline_coordinator.dart';
import '../offline/data/progress_sync.dart';
import '../reader/application/reader_providers.dart';
import '../reader/presentation/ebook_presentation.dart';
import '../reader/presentation/reader_content_bounds.dart';

/// On OS memory pressure Flutter already clears its decoded ImageCache; this
/// also drops Inkora's encoded LRUs and optional native paper tile. These refill
/// from their disk tiers, so trimming never loses user data.
final memoryPressureProvider = Provider<void>((ref) {
  final observer = _MemoryPressureObserver(() {
    DiagnosticLog.shared.warning('app', 'memory_pressure');
    ReaderContentBounds.cache.clear();
    unawaited(EbookPresentation.trimMemory());
    // ignore: deprecated_member_use, riverpod 3.5.0 deprecates `exists` before shipping `provider.exist`.
    if (ref.exists(coverRepositoryProvider)) {
      ref.read(coverRepositoryProvider).asData?.value?.trimMemory();
    }
    // ignore: deprecated_member_use, riverpod 3.5.0 deprecates `exists` before shipping `provider.exist`.
    if (ref.exists(offlineCoordinatorProvider)) {
      final remote = ref
          .read(offlineCoordinatorProvider)
          .asData
          ?.value
          ?.sync
          .remote;
      if (remote is KomgaProgressRemote) remote.trimMemory();
    }
    // Never instantiate an inactive reader repository just to trim it.
    // ignore: deprecated_member_use, riverpod 3.5.0 deprecates `exists` before shipping `provider.exist`.
    if (ref.exists(readerRepositoryProvider)) {
      ref.read(readerRepositoryProvider).asData?.value?.memory.clear();
    }
  });
  WidgetsBinding.instance.addObserver(observer);
  ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
});

final class _MemoryPressureObserver with WidgetsBindingObserver {
  _MemoryPressureObserver(this.onPressure);
  final VoidCallback onPressure;
  @override
  void didHaveMemoryPressure() => onPressure();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      ReaderContentBounds.cache.pause(state != AppLifecycleState.resumed);
}
