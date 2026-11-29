import 'download_progress.dart';

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/diagnostics/diagnostic_log.dart';
import '../../core/errors/failure_kind.dart';
import '../../core/network/komga/api_failure.dart';
import '../../core/network/komga/komga_client.dart';
import '../../reader/data/komga_reader_remote.dart';
import '../../reader/data/page_network_gate.dart';
import '../../reader/data/reader_asset_store.dart';
import '../../reader/domain/page_source.dart';
import '../../reader/domain/reader_manifest.dart';
import 'download_store.dart';

typedef DownloadTransfer =
    Future<({String mediaType, int byteLength})> Function(
      ReaderManifest manifest,
      int page,
      File file,
      CancelToken token,
      int maximumBytes,
    );

/// Concurrent page transfers per job (within the shared network gate).
const downloadPageConcurrency = 2;

/// A page slower than this is logged individually.
const _slowPage = Duration(seconds: 8);

/// Counters for one run of a job, reported when it ends.
final class _RunStats {
  int done = 0, bytes = 0, failures = 0, preempted = 0;
  Duration slowest = Duration.zero;
  void page(int length, Duration elapsed) {
    done++;
    bytes += length;
    if (elapsed > slowest) slowest = elapsed;
  }
}

typedef DownloadManifestLoader = Future<ReaderManifest> Function(
  String book,
  CancelToken token,
);

final class DownloadScheduler {
  DownloadScheduler(
    this.store,
    this.assets,
    this.gate, {
    required this.loadManifest,
    required this.transfer,
    required this.isCurrent,
    DownloadProgress? progress,
    DiagnosticLog? diagnostics,
  }) : progress = progress ?? DownloadProgress(),
       _log = diagnostics ?? DiagnosticLog.shared;
  factory DownloadScheduler.komga(
    DownloadStore store,
    ReaderAssetStore assets,
    PageNetworkGate gate,
    KomgaClient client,
    bool Function() current,
  ) {
    final progress = DownloadProgress();
    return DownloadScheduler(
      store,
      assets,
      gate,
      loadManifest: (book, token) =>
          KomgaReaderRemote.loadManifest(client, store.accountId, book, token),
      transfer: (manifest, page, file, token, budget) {
        final job = store.id(manifest);
        return client.pageToFile(
          manifest.bookId,
          page,
          file,
          cancelToken: token,
          maximumBytes: budget,
          original: manifest.isDocument,
          onProgress: (received, total) => progress.received(
            job,
            page,
            received,
            total > 0 ? total : manifest.pages[page].sizeBytes,
          ),
        );
      },
      progress: progress,
      isCurrent: current,
    );
  }
  final DownloadProgress progress;
  final DiagnosticLog _log;

  final DownloadStore store;
  final ReaderAssetStore assets;
  final PageNetworkGate gate;
  final DownloadManifestLoader loadManifest;
  final DownloadTransfer transfer;
  final bool Function() isCurrent;
  Future<void>? _work;
  CancelToken? _token;
  CancellationController? _signal;
  String? _active;
  final _enqueuing = <CancelToken>{};
  bool _closed = false, _suspended = false;
  Timer? _retry;
  Future<void> get idle => _work ?? Future.value();
  bool get current => !_closed && isCurrent();

  Future<void> recover() async {
    await store.recover();
    final jobs = await store.jobs();
    _log.info(
      'download',
      'recovered',
      fields: {
        'jobs': jobs.length,
        for (final state in DownloadState.values)
          if (jobs.any((job) => job.state == state))
            state.name: jobs.where((job) => job.state == state).length,
      },
    );
    for (final job in jobs) {
      if (job.state == DownloadState.cancelled ||
          job.state == DownloadState.complete ||
          !await assets.isDownloaded(job.manifest)) {
        continue;
      }
      final intact = await assets.verifyDownloadedManifest(job.manifest);
      if (intact) {
        await store.state(job.id, DownloadState.complete);
        await store.clean(job.id);
      }
    }
  }

  Future<String> enqueue(
    String book, {
    FutureOr<bool> Function()? allow,
  }) async {
    if (!current) throw StateError('Download session closed');
    final token = CancelToken();
    final signal = CancellationController();
    final request = PageRequest(
      priority: PagePriority.download,
      onForegroundDemand: token.cancel,
    );
    token.whenCancel.then((_) => signal.cancel());
    _enqueuing.add(token);
    var acquired = false;
    ReaderManifest? manifest;
    try {
      await gate.acquire(signal, request);
      acquired = true;
      manifest = await loadManifest(book, token);
      final admitted = allow == null || await allow();
      if (!current || token.isCancelled || !admitted) {
        throw StateError('Download session closed');
      }
      final id = await store.enqueue(manifest);
      _log.info(
        'download',
        'enqueued',
        fields: {'job': _short(id), 'book': book, ..._manifestFields(manifest)},
      );
      kick();
      return id;
    } catch (error, trace) {
      if (!_cancelled(error)) {
        await _logEnqueueFailure(book, manifest, error, trace);
      }
      rethrow;
    } finally {
      if (acquired) gate.release(request);
      _enqueuing.remove(token);
    }
  }

  static String _short(String id) => id.length > 10 ? id.substring(0, 10) : id;

  static Map<String, Object?> _manifestFields(ReaderManifest manifest) {
    var largest = 0, total = 0;
    for (final page in manifest.pages) {
      total += page.sizeBytes;
      if (page.sizeBytes > largest) largest = page.sizeBytes;
    }
    return {
      'title': manifest.title,
      'revision': _short(manifest.revision),
      'kind': manifest.isDocument ? 'document' : 'pages',
      'pages': manifest.assetCount,
      'total_bytes': total,
      'largest_page_bytes': largest,
      'page_limit_bytes': manifest.maximumAssetBytes,
    };
  }

  Future<void> _logEnqueueFailure(
    String book,
    ReaderManifest? manifest,
    Object error,
    StackTrace trace,
  ) async {
    int? occupied;
    try {
      occupied = await store.occupied();
    } catch (_) {
      // Optional context only.
    }
    _log.error(
      'download',
      'enqueue_failed',
      fields: {
        'book': book,
        'stage': manifest == null ? 'manifest' : 'admission',
        if (manifest != null) ..._manifestFields(manifest),
        'quota_bytes': store.quota,
        'occupied_bytes': occupied,
      },
      error: error,
      stackTrace: trace,
    );
  }

  void kick() {
    if (_work != null || !current || _suspended) return;
    _retry?.cancel();
    final work = _run();
    _work = work;
    unawaited(
      work
          .whenComplete(() {
            _work = null;
            unawaited(_armRetry().catchError((Object _) {}));
          })
          .catchError((Object _) {}),
    );
  }

  /// Wake only for queued work, at its backoff time; an idle queue arms nothing.
  Future<void> _armRetry() async {
    if (!current || _suspended) return;
    final next = await store.nextQueuedAt();
    if (next == null || !current || _suspended || _work != null) return;
    final delay = next - DateTime.now().millisecondsSinceEpoch;
    _retry?.cancel();
    _retry = Timer(
      Duration(milliseconds: delay.clamp(250, 5 * 60 * 1000)),
      kick,
    );
  }

  Future<void> suspend(bool value) async {
    if (value != _suspended) {
      _log.info('download', value ? 'suspended' : 'resumed_network');
    }
    _suspended = value;
    if (value) {
      for (final token in _enqueuing) {
        token.cancel();
      }
      _token?.cancel();
      _signal?.cancel();
      await idle;
    } else {
      kick();
    }
  }

  Future<void> pause(String id) async {
    final job = await store.job(id);
    _log.info(
      'download',
      'paused_by_user',
      fields: {'job': _short(id), 'book': job?.bookId},
    );
    await store.state(id, DownloadState.paused);
    if (_active == id) {
      _token?.cancel();
      _signal?.cancel();
      await idle;
    }
  }

  Future<void> resume(String id) async {
    final job = await store.job(id);
    if (job == null ||
        job.state == DownloadState.complete ||
        job.state == DownloadState.cancelled) {
      return;
    }
    _log.info(
      'download',
      'resumed_by_user',
      fields: {'job': _short(id), 'book': job.bookId, 'was': job.state},
    );
    await store.state(id, DownloadState.queued);
    kick();
  }

  Future<void> cancel(String id) async {
    final cancelling = await store.job(id);
    _log.info(
      'download',
      'cancelled_by_user',
      fields: {'job': _short(id), 'book': cancelling?.bookId},
    );
    await store.state(id, DownloadState.cancelled);
    if (_active == id) {
      _token?.cancel();
      _signal?.cancel();
      await idle;
    }
    final job = await store.job(id);
    if (job != null) await assets.removeDownload(job.manifest);
    await store.clean(id);
    await store.state(id, DownloadState.cancelled);
  }

  Future<void> _checkJob(DownloadJob job, CancelToken token) async {
    if (!current ||
        _suspended ||
        token.isCancelled ||
        await store.stateOf(job.id) != DownloadState.running) {
      throw const ReaderFailure(FailureKind.cancelled, 'Download interrupted.');
    }
  }

  Future<ReaderManifest> _manifest(
    String book,
    CancelToken token,
    CancellationSignal signal,
  ) async {
    final request = PageRequest(
      priority: PagePriority.download,
      onForegroundDemand: token.cancel,
    );
    await gate.acquire(signal, request);
    try {
      return await loadManifest(book, token);
    } finally {
      gate.release(request);
    }
  }

  static bool _cancelled(Object error) =>
      (error is ReaderFailure && error.kind == FailureKind.cancelled) ||
      (error is ApiFailure && error.kind == FailureKind.cancelled);

  /// Returns false when a borrowed foreground slot was reclaimed by the
  /// reader: only that page is cancelled and the caller requeues it.
  Future<bool> _downloadPage(
    DownloadJob job,
    int page,
    Map<int, DownloadAsset> parts,
    CancelToken token,
    CancellationSignal signal,
    _RunStats stats, {
    bool borrow = false,
  }) async {
    await _checkJob(job, token);
    final timer = Stopwatch()..start();
    final partial = store.file(job.id, page, partial: true);
    await partial.parent.create(recursive: true);
    // A borrowed transfer is preempted alone; the job keeps its other stream.
    final pageToken = borrow ? CancelToken() : token;
    final pageSignal = borrow ? CancellationController() : signal;
    var preempted = false;
    if (borrow) {
      unawaited(token.whenCancel.then((_) => pageToken.cancel()));
      unawaited(
        pageToken.whenCancel.then(
          (_) => (pageSignal as CancellationController).cancel(),
        ),
      );
    }
    final request = PageRequest(
      priority: PagePriority.download,
      borrowForegroundSlot: borrow,
      onForegroundDemand: borrow
          ? () {
              preempted = true;
              pageToken.cancel();
            }
          : token.cancel,
      maximumBytes: job.manifest.isDocument
          ? 0
          : store.pageBudget(job.manifest, page),
    );
    try {
      await gate.acquire(pageSignal, request);
    } catch (_) {
      if (preempted && !token.isCancelled) return false;
      rethrow;
    }
    try {
      // Token-to-signal propagation is asynchronous: never start a transfer
      // admitted just after its job or borrowed slot was cancelled.
      if (token.isCancelled || pageToken.isCancelled) {
        if (preempted && !token.isCancelled) return false;
        throw const ReaderFailure(
          FailureKind.cancelled,
          'Download interrupted.',
        );
      }
      final ({String mediaType, int byteLength}) result;
      try {
        result = await transfer(
          job.manifest,
          page,
          partial,
          pageToken,
          store.pageBudget(job.manifest, page),
        );
      } catch (_) {
        if (preempted && !token.isCancelled) return false;
        rethrow;
      }
      await _checkJob(job, token);
      if (await partial.length() != result.byteLength ||
          result.byteLength > store.pageBudget(job.manifest, page) ||
          (job.manifest.pages[page].sizeBytes > 0 &&
              result.byteLength != job.manifest.pages[page].sizeBytes)) {
        throw const ReaderFailure(
          FailureKind.corruptContent,
          'Invalid downloaded length.',
        );
      }
      final inspected = await inspectDownloadAsset(
        partial,
        result.mediaType,
        maximumBytes: store.pageBudget(job.manifest, page),
      );
      final ready = store.file(job.id, page);
      await partial.rename(ready.path);
      await _checkJob(job, token);
      final asset = DownloadAsset(
        ready,
        inspected.checksum,
        result.mediaType,
        result.byteLength,
      );
      await store.record(job.id, page, asset);
      parts[page] = asset;
      progress.verified(job.id, page);
      stats.page(result.byteLength, timer.elapsed);
      if (stats.done % 25 == 0 || timer.elapsed > _slowPage) {
        _log.info(
          'download',
          'page_done',
          fields: {
            'job': _short(job.id),
            'book': job.bookId,
            'page': page,
            'bytes': result.byteLength,
            'elapsed_ms': timer.elapsedMilliseconds,
            'media_type': result.mediaType,
            'done': stats.done,
            'slow': timer.elapsed > _slowPage,
          },
        );
      }
      return true;
    } finally {
      gate.release(request);
      if (await partial.exists()) await partial.delete();
    }
  }

  /// Raw transport errors raised while a body streams (reset, TLS, timeout)
  /// are as transient as the mapped [ApiFailure] kinds.
  static FailureKind? _kindOf(Object error) => switch (error) {
    ApiFailure() => error.kind,
    ReaderFailure() => error.kind,
    SocketException() ||
    HttpException() ||
    TlsException() ||
    TimeoutException() => FailureKind.transientNetwork,
    _ => null,
  };

  Future<void> _run() async {
    for (final job in await store.jobs()) {
      if (!current || _suspended) return;
      if (job.state != DownloadState.queued ||
          job.retryAt > DateTime.now().millisecondsSinceEpoch) {
        continue;
      }
      _active = job.id;
      final token = CancelToken();
      final signal = CancellationController();
      _token = token;
      _signal = signal;
      token.whenCancel.then((_) => signal.cancel());
      await store.state(job.id, DownloadState.running);
      final stats = _RunStats();
      final timer = Stopwatch()..start();
      var stage = 'manifest';
      try {
        final latest = await _manifest(job.manifest.bookId, token, signal);
        if (latest.revision != job.manifest.revision) {
          throw const ReaderFailure(
            FailureKind.corruptContent,
            'Book changed. Cancel and download its new revision.',
          );
        }
        stage = 'pages';
        final parts = await store.parts(job.id);
        progress.begin(job.id, job.manifest.assetCount, parts.keys);
        final missing = [
          for (var page = 0; page < job.manifest.assetCount; page++)
            if (!parts.containsKey(page)) page,
        ];
        _log.info(
          'download',
          'job_started',
          fields: {
            'job': _short(job.id),
            'book': job.bookId,
            'attempt': job.attempt,
            'pages': job.manifest.assetCount,
            'missing': missing.length,
            'kind': job.manifest.isDocument ? 'document' : 'pages',
            'revision': _short(job.revision),
            'title': job.title,
          },
        );
        // A small fixed pool hides per-page round-trip latency. The first
        // stream uses the regular speculative slot; extra streams borrow the
        // reader's reserved slot and are preempted page-by-page on demand.
        Object? failure;
        StackTrace? failureTrace;
        Future<void> worker({required bool borrow}) async {
          while (missing.isNotEmpty && failure == null) {
            final page = missing.removeAt(0);
            final pageTimer = Stopwatch()..start();
            try {
              if (!await _downloadPage(
                job,
                page,
                parts,
                token,
                signal,
                stats,
                borrow: borrow,
              )) {
                // Reader reclaimed the borrowed slot: hand the page back and
                // continue on the job's regular stream only.
                stats.preempted++;
                missing.insert(0, page);
                return;
              }
            } catch (error, trace) {
              if (!_cancelled(error)) {
                stats.failures++;
                _log.warning(
                  'download',
                  'page_failed',
                  fields: {
                    'job': _short(job.id),
                    'book': job.bookId,
                    'page': page,
                    'borrowed': borrow,
                    'elapsed_ms': pageTimer.elapsedMilliseconds,
                  },
                  error: error,
                );
              }
              // Keep the root cause, not a sibling's induced cancellation.
              if (failure == null ||
                  (_cancelled(failure!) && !_cancelled(error))) {
                failure = error;
                failureTrace = trace;
              }
              // Siblings finish (and record) their in-flight page, then stop.
              return;
            }
          }
        }

        await Future.wait([
          for (var i = 0; i < downloadPageConcurrency; i++)
            worker(borrow: i > 0),
        ]);
        if (failure != null) {
          Error.throwWithStackTrace(failure!, failureTrace!);
        }
        stage = 'final_manifest';
        final finalManifest = await _manifest(
          job.manifest.bookId,
          token,
          signal,
        );
        if (finalManifest.revision != job.manifest.revision) {
          throw const ReaderFailure(
            FailureKind.corruptContent,
            'Book changed during download.',
          );
        }
        await _checkJob(job, token);
        stage = 'verify';
        await store.state(job.id, DownloadState.verifying);
        await assets.installVerifiedDownload(finalManifest, parts, signal);
        if (!current || signal.isCancelled) {
          throw const ReaderFailure(
            FailureKind.cancelled,
            'Download interrupted.',
          );
        }
        await store.state(job.id, DownloadState.complete);
        await store.clean(job.id);
        final seconds = timer.elapsedMilliseconds / 1000;
        _log.info(
          'download',
          'job_completed',
          fields: {
            'job': _short(job.id),
            'book': job.bookId,
            'pages': job.manifest.assetCount,
            'fetched_pages': stats.done,
            'bytes': stats.bytes,
            'elapsed_ms': timer.elapsedMilliseconds,
            'avg_kbps': seconds > 0
                ? (stats.bytes / 1024 / seconds).round()
                : 0,
            'slowest_page_ms': stats.slowest.inMilliseconds,
            'page_failures': stats.failures,
            'preempted': stats.preempted,
          },
        );
      } catch (error, trace) {
        final state = await store.stateOf(job.id);
        if (state == DownloadState.running ||
            state == DownloadState.verifying) {
          final kind = _kindOf(error);
          final retryable =
              kind == FailureKind.cancelled ||
              kind == FailureKind.offlineUnavailable ||
              kind == FailureKind.transientNetwork ||
              kind == FailureKind.serverRejected ||
              kind == FailureKind.rateLimited;
          final attempt = kind == FailureKind.cancelled
              ? job.attempt
              : job.attempt + 1;
          final retryAfter = retryable
              ? kind == FailureKind.cancelled
                    ? 250
                    : 1000 * (1 << attempt.clamp(0, 8))
              : 0;
          final message = kind == FailureKind.cancelled
              ? null
              : error is FileSystemException
              ? 'Storage unavailable or full. Free space and retry.'
              : error is ReaderFailure
              ? error.message
              : error is ApiFailure
              ? error.message
              : 'Download failed. Retry when ready.';
          _logJobEnd(
            job,
            stage: stage,
            state: retryable ? 'retry' : 'failed',
            stats: stats,
            timer: timer,
            attempt: attempt,
            retryInMs: retryAfter,
            shown: message,
            error: error,
            trace: trace,
            typed: kind != null,
          );
          await store.state(
            job.id,
            retryable ? DownloadState.queued : DownloadState.failed,
            error: message,
            attempt: attempt,
            retryAt: retryable
                ? DateTime.now().millisecondsSinceEpoch + retryAfter
                : 0,
          );
        }
      } finally {
        _active = null;
        if (identical(_token, token)) _token = null;
        if (identical(_signal, signal)) _signal = null;
      }
    }
  }

  void _logJobEnd(
    DownloadJob job, {
    required String stage,
    required String state,
    required _RunStats stats,
    required Stopwatch timer,
    required int attempt,
    required int retryInMs,
    required String? shown,
    required Object error,
    required StackTrace trace,
    required bool typed,
  }) {
    if (_cancelled(error)) {
      _log.debug(
        'download',
        'job_interrupted',
        fields: {
          'job': _short(job.id),
          'book': job.bookId,
          'stage': stage,
          'done': stats.done,
          'elapsed_ms': timer.elapsedMilliseconds,
        },
      );
      return;
    }
    final fields = {
      'job': _short(job.id),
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
      _log.warning('download', 'job_retry', fields: fields, error: error);
    } else {
      // An unexpected error type is a bug candidate: keep its stack.
      _log.error(
        'download',
        'job_failed',
        fields: fields,
        error: error,
        stackTrace: typed ? null : trace,
      );
    }
  }

  void close() {
    progress.close();
    for (final token in _enqueuing) {
      token.cancel();
    }
    _closed = true;
    _retry?.cancel();
    _token?.cancel();
    _signal?.cancel();
  }
}
