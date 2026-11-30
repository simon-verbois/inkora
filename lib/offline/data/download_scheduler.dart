import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/diagnostics/diagnostic_log.dart';
import '../../core/errors/failure_kind.dart';
import '../../core/network/komga/komga_client.dart';
import '../../reader/data/komga_reader_remote.dart';
import '../../reader/data/page_network_gate.dart';
import '../../reader/data/reader_asset_store.dart';
import '../../reader/domain/page_source.dart';
import '../../reader/domain/reader_manifest.dart';
import 'download_progress.dart';
import 'download_retry_policy.dart';
import 'download_store.dart';
import 'download_telemetry.dart';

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

  /// Completes when the active job's run (including its final state write)
  /// has ended; pause and cancel wait for that job only, never the queue.
  Completer<void>? _activeDone;
  final _enqueuing = <CancelToken>{};

  /// Staged pages hashed by this process (downloaded or re-verified), per
  /// job. Others were staged before a restart and are re-hashed once.
  final _trusted = <String, Set<int>>{};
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
    unawaited(token.whenCancel.then((_) => signal.cancel()));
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
        fields: {
          'job': shortDownloadId(id),
          'book': book,
          ...downloadManifestFields(manifest),
        },
      );
      kick();
      return id;
    } catch (error, trace) {
      if (!isDownloadCancellation(error)) {
        await _logEnqueueFailure(book, manifest, error, trace);
      }
      rethrow;
    } finally {
      if (acquired) gate.release(request);
      _enqueuing.remove(token);
    }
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
        if (manifest != null) ...downloadManifestFields(manifest),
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
      fields: {'job': shortDownloadId(id), 'book': job?.bookId},
    );
    await store.state(id, DownloadState.paused);
    await _interrupt(id);
  }

  /// Stops [id] when it is the active job and waits for that job's run to
  /// end. The queue then continues with the next job in the background.
  Future<void> _interrupt(String id) async {
    final done = _activeDone;
    if (_active != id || done == null) return;
    _token?.cancel();
    _signal?.cancel();
    await done.future;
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
      fields: {
        'job': shortDownloadId(id),
        'book': job.bookId,
        'was': job.state,
      },
    );
    await store.state(id, DownloadState.queued);
    kick();
  }

  Future<void> cancel(String id) async {
    final cancelling = await store.job(id);
    _log.info(
      'download',
      'cancelled_by_user',
      fields: {'job': shortDownloadId(id), 'book': cancelling?.bookId},
    );
    await store.state(id, DownloadState.cancelled);
    await _interrupt(id);
    final job = await store.job(id);
    if (job != null) await assets.removeDownload(job.manifest);
    await store.clean(id);
    _trusted.remove(id);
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

  /// Re-hashes pages staged before this process started (recovery checks
  /// lengths only). A mismatching page is dropped and downloaded again in
  /// this run instead of failing installation.
  Future<void> _verifyStaged(
    DownloadJob job,
    Map<int, DownloadAsset> parts,
    CancelToken token,
  ) async {
    final trusted = _trusted[job.id] ??= {};
    for (final MapEntry(key: page, value: asset) in parts.entries.toList()) {
      if (trusted.contains(page)) continue;
      await _checkJob(job, token);
      var intact = false;
      try {
        final inspected = await inspectDownloadAsset(
          asset.file,
          asset.mediaType,
          maximumBytes: store.pageBudget(job.manifest, page),
        );
        intact =
            inspected.checksum == asset.checksum &&
            inspected.byteLength == asset.byteLength;
      } catch (_) {
        // Missing, unreadable or invalid bytes: download the page again.
      }
      if (intact) {
        trusted.add(page);
        continue;
      }
      _log.warning(
        'download',
        'staged_page_rejected',
        fields: {
          'job': shortDownloadId(job.id),
          'book': job.bookId,
          'page': page,
        },
      );
      parts.remove(page);
      await store.forgetPart(job.id, page);
      if (await asset.file.exists()) await asset.file.delete();
    }
  }

  /// Returns false when a borrowed foreground slot was reclaimed by the
  /// reader: only that page is cancelled and the caller requeues it.
  Future<bool> _downloadPage(
    DownloadJob job,
    int page,
    Map<int, DownloadAsset> parts,
    CancelToken token,
    CancellationSignal signal,
    DownloadRunStats stats, {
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
      final asset = await store.publishStagedPage(
        job.id,
        job.manifest,
        page,
        partial,
        result.mediaType,
        beforeRecord: () => _checkJob(job, token),
      );
      parts[page] = asset;
      (_trusted[job.id] ??= {}).add(page);
      progress.verified(job.id, page);
      stats.page(result.byteLength, timer.elapsed);
      if (stats.done % 25 == 0 || timer.elapsed > slowDownloadPage) {
        _log.info(
          'download',
          'page_done',
          fields: {
            'job': shortDownloadId(job.id),
            'book': job.bookId,
            'page': page,
            'bytes': result.byteLength,
            'elapsed_ms': timer.elapsedMilliseconds,
            'media_type': result.mediaType,
            'done': stats.done,
            'slow': timer.elapsed > slowDownloadPage,
          },
        );
      }
      return true;
    } finally {
      gate.release(request);
      if (await partial.exists()) await partial.delete();
    }
  }

  /// Each job is claimed atomically from the durable queue right before it
  /// runs, so a pause or cancel of a queued job always wins.
  Future<void> _run() async {
    while (current && !_suspended) {
      final job = await store.claimNext(DateTime.now().millisecondsSinceEpoch);
      if (job == null) return;
      await _runJob(job);
    }
  }

  Future<void> _runJob(DownloadJob job) async {
    final done = Completer<void>();
    final token = CancelToken();
    final signal = CancellationController();
    _active = job.id;
    _activeDone = done;
    _token = token;
    _signal = signal;
    unawaited(token.whenCancel.then((_) => signal.cancel()));
    final stats = DownloadRunStats();
    final timer = Stopwatch()..start();
    var stage = 'manifest';
    try {
      // A suspension, close or user action that landed during the claim.
      await _checkJob(job, token);
      final latest = await _manifest(job.manifest.bookId, token, signal);
      if (latest.revision != job.manifest.revision) {
        throw const ReaderFailure(
          FailureKind.corruptContent,
          'Book changed. Cancel and download its new revision.',
        );
      }
      stage = 'pages';
      final parts = await store.parts(job.id);
      await _verifyStaged(job, parts, token);
      progress.begin(job.id, job.manifest.assetCount, parts.keys);
      final missing = [
        for (var page = 0; page < job.manifest.assetCount; page++)
          if (!parts.containsKey(page)) page,
      ];
      _log.info(
        'download',
        'job_started',
        fields: {
          'job': shortDownloadId(job.id),
          'book': job.bookId,
          'attempt': job.attempt,
          'pages': job.manifest.assetCount,
          'missing': missing.length,
          'kind': job.manifest.isDocument ? 'document' : 'pages',
          'revision': shortDownloadId(job.revision),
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
            if (!isDownloadCancellation(error)) {
              stats.failures++;
              _log.warning(
                'download',
                'page_failed',
                fields: {
                  'job': shortDownloadId(job.id),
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
                (isDownloadCancellation(failure!) &&
                    !isDownloadCancellation(error))) {
              failure = error;
              failureTrace = trace;
            }
            // Siblings finish (and record) their in-flight page, then stop.
            return;
          }
        }
      }

      await Future.wait([
        for (var i = 0; i < downloadPageConcurrency; i++) worker(borrow: i > 0),
      ]);
      if (failure != null) {
        Error.throwWithStackTrace(failure!, failureTrace!);
      }
      stage = 'final_manifest';
      final finalManifest = await _manifest(job.manifest.bookId, token, signal);
      if (finalManifest.revision != job.manifest.revision) {
        throw const ReaderFailure(
          FailureKind.corruptContent,
          'Book changed during download.',
        );
      }
      await _checkJob(job, token);
      stage = 'verify';
      if (!await store.transition(
        job.id,
        from: const {DownloadState.running},
        to: DownloadState.verifying,
        attempt: job.attempt,
      )) {
        throw const ReaderFailure(
          FailureKind.cancelled,
          'Download interrupted.',
        );
      }
      await assets.installVerifiedDownload(finalManifest, parts, signal);
      if (!current || signal.isCancelled) {
        throw const ReaderFailure(
          FailureKind.cancelled,
          'Download interrupted.',
        );
      }
      // A pause landing after verified installation cannot un-install the
      // book, so completion wins over it; a cancellation still wins and
      // removes the files once this run ends.
      if (!await store.transition(
        job.id,
        from: const {DownloadState.verifying, DownloadState.paused},
        to: DownloadState.complete,
      )) {
        throw const ReaderFailure(
          FailureKind.cancelled,
          'Download interrupted.',
        );
      }
      await store.clean(job.id);
      _trusted.remove(job.id);
      final seconds = timer.elapsedMilliseconds / 1000;
      _log.info(
        'download',
        'job_completed',
        fields: {
          'job': shortDownloadId(job.id),
          'book': job.bookId,
          'pages': job.manifest.assetCount,
          'fetched_pages': stats.done,
          'bytes': stats.bytes,
          'elapsed_ms': timer.elapsedMilliseconds,
          'avg_kbps': seconds > 0 ? (stats.bytes / 1024 / seconds).round() : 0,
          'slowest_page_ms': stats.slowest.inMilliseconds,
          'page_failures': stats.failures,
          'preempted': stats.preempted,
        },
      );
    } catch (error, trace) {
      final decision = downloadRetryDecision(error, job.attempt);
      final DownloadRetryDecision(
        :retryable,
        :attempt,
        retryInMs: retryAfter,
        :message,
      ) = decision;
      // Only a job this run still owns is requeued or failed: a user
      // pause or cancel that landed meanwhile is never overwritten.
      final owned = await store.transition(
        job.id,
        from: const {DownloadState.running, DownloadState.verifying},
        to: retryable ? DownloadState.queued : DownloadState.failed,
        error: message,
        attempt: attempt,
        retryAt: retryable
            ? DateTime.now().millisecondsSinceEpoch + retryAfter
            : 0,
      );
      if (owned) {
        logDownloadJobEnd(
          _log,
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
          typed: decision.kind != null,
        );
      }
    } finally {
      if (_active == job.id) _active = null;
      if (identical(_activeDone, done)) _activeDone = null;
      if (identical(_token, token)) _token = null;
      if (identical(_signal, signal)) _signal = null;
      done.complete();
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
