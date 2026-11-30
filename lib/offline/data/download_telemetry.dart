import '../../core/diagnostics/diagnostic_log.dart';
import '../../reader/domain/reader_manifest.dart';
import 'download_job.dart';
import 'download_retry_policy.dart';

/// A page slower than this is logged individually.
const slowDownloadPage = Duration(seconds: 8);

/// Counters for one run of a job, reported when it ends.
final class DownloadRunStats {
  int done = 0, bytes = 0, failures = 0, preempted = 0;
  Duration slowest = Duration.zero;
  void page(int length, Duration elapsed) {
    done++;
    bytes += length;
    if (elapsed > slowest) slowest = elapsed;
  }
}

String shortDownloadId(String id) => id.length > 10 ? id.substring(0, 10) : id;

Map<String, Object?> downloadManifestFields(ReaderManifest manifest) {
  var largest = 0, total = 0;
  for (final page in manifest.pages) {
    total += page.sizeBytes;
    if (page.sizeBytes > largest) largest = page.sizeBytes;
  }
  return {
    'title': manifest.title,
    'revision': shortDownloadId(manifest.revision),
    'kind': manifest.isDocument ? 'document' : 'pages',
    'pages': manifest.assetCount,
    'total_bytes': total,
    'largest_page_bytes': largest,
    'page_limit_bytes': manifest.maximumAssetBytes,
  };
}

/// Logs how a failed or interrupted job run ended.
void logDownloadJobEnd(
  DiagnosticLog log,
  DownloadJob job, {
  required String stage,
  required String state,
  required DownloadRunStats stats,
  required Stopwatch timer,
  required int attempt,
  required int retryInMs,
  required String? shown,
  required Object error,
  required StackTrace trace,
  required bool typed,
}) {
  if (isDownloadCancellation(error)) {
    log.debug(
      'download',
      'job_interrupted',
      fields: {
        'job': shortDownloadId(job.id),
        'book': job.bookId,
        'stage': stage,
        'done': stats.done,
        'elapsed_ms': timer.elapsedMilliseconds,
      },
    );
    return;
  }
  final fields = {
    'job': shortDownloadId(job.id),
    'book': job.bookId,
    'stage': stage,
    'attempt': attempt,
    'retry_in_s': retryInMs ~/ 1000,
    'done': stats.done,
    'bytes': stats.bytes,
    'page_failures': stats.failures,
    'elapsed_ms': timer.elapsedMilliseconds,
    'shown': shown,
  };
  if (state == 'retry') {
    log.warning('download', 'job_retry', fields: fields, error: error);
  } else {
    // An unexpected error type is a bug candidate: keep its stack.
    log.error(
      'download',
      'job_failed',
      fields: fields,
      error: error,
      stackTrace: typed ? null : trace,
    );
  }
}
