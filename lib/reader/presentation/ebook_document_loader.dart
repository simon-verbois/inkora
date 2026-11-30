import 'dart:async';

import '../../core/diagnostics/diagnostic_log.dart';
import '../../offline/data/download_store.dart';
import '../data/ebook_bookmarks.dart';
import '../domain/ebook_locator.dart';

/// Bookmarks are optional bookkeeping: a failed read is logged and the book
/// opens without them.
Future<List<EbookLocator>> readOptionalEbookBookmarks(
  EbookBookmarks bookmarks,
  String bookId,
) async {
  try {
    return await bookmarks.read();
  } catch (error) {
    DiagnosticLog.shared.warning(
      'reader',
      'ebook_bookmarks_failed',
      fields: {'book': bookId},
      error: error,
    );
    return [];
  }
}

/// Waits for a queued ebook download to complete. A failed, cancelled or
/// paused job, or [cancel] when the reader closes, ends the wait with an error.
final class EbookDownloadWait {
  StreamSubscription<List<DownloadJob>>? _watch;
  Completer<void>? _done;

  Future<void> until(DownloadStore store, String jobId) async {
    final done = _done = Completer<void>();
    _watch = store.watch().listen(
      (jobs) {
        if (done.isCompleted) return;
        final current = jobs.where((j) => j.id == jobId).firstOrNull;
        if (current?.state == DownloadState.failed ||
            current?.state == DownloadState.cancelled ||
            current?.state == DownloadState.paused) {
          done.completeError(
            const FormatException('Ebook download interrupted'),
          );
        } else if (current?.state == DownloadState.complete) {
          done.complete();
        }
      },
      onError: (Object error, StackTrace trace) {
        if (!done.isCompleted) done.completeError(error, trace);
      },
    );
    try {
      await done.future;
    } finally {
      await _watch?.cancel();
      _watch = null;
      _done = null;
    }
  }

  void cancel() {
    unawaited(_watch?.cancel());
    final done = _done;
    if (done != null && !done.isCompleted) {
      done.completeError(const FormatException('Reader closed'));
    }
  }
}
