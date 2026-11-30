import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/diagnostics/diagnostic_log.dart';
import '../../features/connection/domain/session.dart';
import '../../reader/application/reader_network_policy.dart';
import '../../reader/data/reader_asset_store.dart';
import '../data/download_ahead_store.dart';
import '../data/download_retention_store.dart';
import '../data/download_scheduler.dart';
import '../data/download_store.dart';
import '../data/progress_sync.dart';
import 'background_transfer.dart';
import 'native_transfer_handoff.dart';

// Providers and the native handoff live in their own files; re-exported so
// existing imports of this file keep compiling.
export 'offline_providers.dart';

/// Owns one account generation. Native transfers stop before foreground reader
/// admission; event-driven replay never blocks a local locator transaction.
final class OfflineCoordinator with WidgetsBindingObserver {
  OfflineCoordinator(
    this.store,
    this.assets,
    this.session,
    this.downloads,
    this.sync,
    this.background,
    this.isCurrent, {
    this.bookInUse = _notInUse,
  });
  final DownloadStore store;
  final ReaderAssetStore assets;
  final SavedSession session;
  final DownloadScheduler downloads;
  final ProgressSync sync;
  final BackgroundTransfer background;
  final bool Function() isCurrent;
  final bool Function(String) bookInUse;
  static bool _notInUse(String _) => false;
  Timer? _timer;
  StreamSubscription<({bool hasWork, int? dueAt})>? _progressSubscription;
  StreamSubscription<bool>? _downloadSubscription;
  StreamSubscription<List<String>>? _aheadSubscription;
  List<String> _aheadTargets = const [];
  bool _aheadPending = false;
  int _aheadGeneration = 0;
  Future<void>? _aheadWork;
  bool _progressWork = false, _downloadWork = false;
  int _monitorGeneration = 0, _retryGeneration = 0;
  Future<void>? _replayWork;
  bool _closed = false, _backgrounded = false, _recovered = false;
  Future<void> _lifecycle = Future.value();
  bool get current => !_closed && isCurrent();
  Future<void> start() async {
    _backgrounded = appInitiallyBackgrounded();
    WidgetsBinding.instance.addObserver(this);
    // An iOS background wake may create the engine while URLSession still owns
    // transfers. Recovery and foreground admission must wait for an actual resume.
    _lifecycle = _foreground();
    try {
      await _lifecycle;
    } catch (error, trace) {
      // A native start failure (for example a background transfer that is
      // still stopping) must not leave a half-started coordinator observing
      // lifecycle events: close it and let the provider report the error.
      DiagnosticLog.shared.error(
        'download',
        'offline_start_failed',
        error: error,
        stackTrace: trace,
      );
      _lifecycle = Future.value();
      close();
      rethrow;
    }
  }

  /// Fire-and-forget policy tick: failures are logged, never thrown.
  void _tickLater() => unawaited(
    _tick().catchError((Object error, StackTrace trace) {
      DiagnosticLog.shared.warning(
        'download',
        'policy_tick_failed',
        error: error,
      );
    }),
  );

  /// Durable writes wake replay; only a queued head's due time arms a timer.
  void _startMonitoring() {
    if (!current || _backgrounded || _progressSubscription != null) return;
    final generation = ++_monitorGeneration;
    _progressSubscription = sync.store.watchReplaySchedule().listen((work) {
      if (!current || _backgrounded || generation != _monitorGeneration) return;
      _progressWork = work.hasWork;
      _updatePolicyWatch();
      _armReplay(work.dueAt);
    });
    _downloadSubscription = store.watchActiveWork().listen((active) {
      if (!current || _backgrounded || generation != _monitorGeneration) return;
      _downloadWork = active;
      _updatePolicyWatch();
    });
    _aheadSubscription = DownloadAheadStore(store.database, store.accountId)
        .watchTargets()
        .listen((targets) {
          if (!current || _backgrounded || generation != _monitorGeneration) {
            return;
          }
          _aheadGeneration++;
          _aheadTargets = targets;
          _aheadPending = targets.isNotEmpty;
          _updatePolicyWatch();
          _tickLater();
        });
  }

  void _updatePolicyWatch() {
    if (!_progressWork && !_downloadWork && !_aheadPending) {
      unawaited(_policySubscription?.cancel());
      _policySubscription = null;
      _policy = null;
      return;
    }
    if (_policySubscription != null) return;
    final generation = _monitorGeneration;
    _policySubscription = ReaderNetworkPolicy.watch().listen((snapshot) {
      if (!current || _backgrounded || generation != _monitorGeneration) return;
      _policy = snapshot;
      _tickLater();
    });
  }

  void _stopMonitoring() {
    _monitorGeneration++;
    _retryGeneration++;
    _timer?.cancel();
    _timer = null;
    unawaited(_progressSubscription?.cancel());
    _progressSubscription = null;
    unawaited(_downloadSubscription?.cancel());
    _downloadSubscription = null;
    _progressWork = _downloadWork = false;
    _aheadGeneration++;
    unawaited(_aheadSubscription?.cancel());
    _aheadSubscription = null;
    _aheadTargets = const [];
    _aheadPending = false;
    unawaited(_policySubscription?.cancel());
    _policySubscription = null;
    _policy = null;
  }

  StreamSubscription<ReaderNetworkSnapshot>? _policySubscription;
  ReaderNetworkSnapshot? _policy;
  String? _loggedPolicy;

  void _armReplay(int? dueAt) {
    _retryGeneration++;
    _timer?.cancel();
    _timer = null;
    if (!current ||
        _backgrounded ||
        _policy == null ||
        _policy!.paused ||
        sync.authenticationExpired ||
        _replayWork != null ||
        dueAt == null) {
      return;
    }
    final delay = dueAt - sync.now();
    _timer = Timer(Duration(milliseconds: delay < 0 ? 0 : delay), _wakeReplay);
  }

  void _wakeReplay() {
    _timer?.cancel();
    _timer = null;
    if (!current || _backgrounded || sync.paused || _replayWork != null) return;
    final work = _replayWork = sync.replay();
    unawaited(
      work.catchError((Object _) {}).whenComplete(() {
        _replayWork = null;
        if (!current || _backgrounded) return;
        final generation = ++_retryGeneration;
        unawaited(
          // A fresh aggregate also catches writes made while this replay ran.
          sync.store
              .nextReplayAt()
              .then((dueAt) {
                if (generation == _retryGeneration) _armReplay(dueAt);
              })
              .catchError((Object _) {}),
        );
      }),
    );
  }

  Future<void> _tick() async {
    if (!current || _backgrounded) return;
    final policy = _policy ?? await ReaderNetworkPolicy.current();
    if (!current || _backgrounded) return;
    final summary =
        'paused=${policy.paused} metered=${policy.constrained} wifi_only=${store.wifiOnly}';
    if (summary != _loggedPolicy) {
      _loggedPolicy = summary;
      DiagnosticLog.shared.info(
        'download',
        'network_policy',
        fields: {
          'paused': policy.paused,
          'metered': policy.constrained,
          'wifi_only': store.wifiOnly,
          'blocks_downloads':
              policy.paused || (store.wifiOnly && policy.constrained),
        },
      );
    }
    await downloads.suspend(
      policy.paused || (store.wifiOnly && policy.constrained),
    );
    if (!current || _backgrounded) return;
    sync.paused = policy.paused;
    _wakeReplay();
    if (!policy.paused && !(store.wifiOnly && policy.constrained)) {
      _refillAhead();
    }
  }

  /// Serial admission through the existing scheduler, never a second transfer
  /// loop. A failed admission waits for another policy/progress/resume event.
  void _refillAhead() {
    if (!_aheadPending || _aheadWork != null) return;
    final generation = _aheadGeneration;
    bool allowed() =>
        current &&
        !_backgrounded &&
        generation == _aheadGeneration &&
        _policy != null &&
        !_policy!.paused &&
        !(store.wifiOnly && _policy!.constrained);
    Future<void> fill() async {
      final jobs = await store.jobs();
      var retry = false;
      for (final book in _aheadTargets) {
        if (!allowed()) return;
        // Honor user pause/cancel and failed-job recovery. Never silently
        // resume one, or refill further volumes instead of that window slot.
        if (jobs.any((job) => job.bookId == book)) continue;
        try {
          await downloads.enqueue(
            book,
            allow: () async {
              // A manual action may have happened while the manifest loaded.
              final latest = await store.jobs();
              return allowed() && !latest.any((job) => job.bookId == book);
            },
          );
        } catch (_) {
          retry = true;
          // Quota/offline failure must not repeatedly fetch other manifests.
          break;
        }
      }
      if (allowed()) _aheadPending = retry;
    }

    _aheadWork = fill().catchError((Object _) {}).whenComplete(() {
      _aheadWork = null;
      if (!current || _backgrounded) return;
      _updatePolicyWatch();
      if (generation != _aheadGeneration) {
        _tickLater();
      }
    });
  }

  Future<void> configure({required int quota, required bool wifiOnly}) async {
    await store.configure(quota: quota, wifiOnly: wifiOnly);
    await _tick();
  }

  Future<void> enqueue(String book) =>
      downloads.enqueue(book).then((_) => _tick());
  Future<void> pause(String job) async {
    await _stopNative();
    await downloads.pause(job);
  }

  Future<void> cancel(String job) async {
    await _stopNative();
    await downloads.cancel(job);
  }

  Future<void> _stopNative() async {
    await background.foreground();
    await _import();
    await background.cancelAccount(store.accountId);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.resumed) {
      // Set the flag synchronously so an outstanding policy query cannot restart
      // Dart work during handoff. Serialize rapid pause/resume transitions.
      _backgrounded = state != AppLifecycleState.resumed;
      final toBackground = _backgrounded;
      if (toBackground) _stopMonitoring();
      _lifecycle = _lifecycle
          .then((_) => toBackground ? _handoff() : _foreground())
          .catchError((Object error, StackTrace trace) {
            DiagnosticLog.shared.warning(
              'download',
              toBackground ? 'background_handoff_failed' : 'resume_failed',
              error: error,
            );
          });
    }
  }

  Future<void> _handoff() async {
    sync.paused = true;
    await downloads.suspend(true);
    if (!current || !_backgrounded) return;
    final policy = await ReaderNetworkPolicy.current();
    if (!current || policy.paused) return;
    final tasks = await nativeHandoffTasks(store, session.endpoint);
    if (!current || !_backgrounded) return;
    try {
      await background.enqueue(
        tasks,
        headers: session.credentials.headers,
        wifiOnly: store.wifiOnly,
      );
    } finally {
      if (!current) await background.cancelAccount(store.accountId);
    }
  }

  Future<void> _foreground() async {
    if (!current || _backgrounded) return;
    await background.foreground();
    if (!current) return;
    await _import();
    await background.cancelAccount(store.accountId);
    if (!_recovered) {
      await background.excludeFromBackup([
        store.directory.path,
        assets.downloadDirectory.path,
      ]);
      await downloads.recover();
      await assets.recoverDownloads();
      await sync.store.recover();
      _recovered = true;
    }
    if (!_backgrounded) {
      // Launch/resume opportunities only: never delete a book during an active
      // reading session or create a background timer just for retention.
      final retention = DownloadRetentionStore(store.database, store.accountId);
      for (final candidate in await retention.due()) {
        if (!current || _backgrounded) break;
        // Recheck policy/progress after each asynchronous removal opportunity.
        if ((await retention.due(jobId: candidate.jobId)).isEmpty) continue;
        if (!current || _backgrounded) break;
        if (bookInUse(candidate.bookId)) continue;
        await downloads.cancel(candidate.jobId);
      }
      _startMonitoring();
      await _tick();
    }
  }

  Future<void> _import() =>
      importNativeResults(background, store, () => current);

  void close() {
    if (_closed) return;
    _closed = true;
    _stopMonitoring();
    WidgetsBinding.instance.removeObserver(this);
    sync.close();
    downloads.close();
    unawaited(
      background.cancelAccount(store.accountId).catchError((Object _) {}),
    );
  }
}
