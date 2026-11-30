import 'dart:async';

import 'package:flutter/widgets.dart';

/// Reading-position persistence shared by the raster and ebook readers.
///
/// Positions are debounced, the latest pending value wins, writes run one at
/// a time in order, and a pending position is written as soon as the app
/// leaves the foreground. [failed] reports the outcome of the latest write;
/// the next successful write clears it.
final class ReaderProgressWriter<T> with WidgetsBindingObserver {
  ReaderProgressWriter({
    required this.save,
    required this.delay,
    this.seal,
    this.onError,
  }) {
    WidgetsBinding.instance.addObserver(this);
  }

  /// Persists one position; failures are reported, never thrown.
  final Future<void> Function(T value) save;

  /// Debounce for [schedule]; [Duration.zero] writes immediately.
  final Duration delay;

  /// Called synchronously when a pending value is committed to the write
  /// queue, e.g. to attach state that applies to the next write only.
  final T Function(T value)? seal;

  /// Called after a failed write, in addition to setting [failed].
  final VoidCallback? onError;

  final failed = ValueNotifier(false);
  T? _pending;
  bool _hasPending = false;
  Timer? _timer;
  Future<void> _writes = Future.value();
  bool _disposed = false;

  /// The value waiting for its debounce, if any.
  T? get pending => _hasPending ? _pending : null;

  /// Completes after every write queued so far has finished.
  Future<void> get idle => _writes;

  /// Replaces the pending value. [immediate] (or a zero [delay]) writes now.
  void schedule(T value, {bool immediate = false}) {
    _pending = value;
    _hasPending = true;
    _timer?.cancel();
    if (immediate || delay == Duration.zero) {
      flush();
    } else {
      _timer = Timer(delay, flush);
    }
  }

  /// Drops the pending value without writing it.
  void discard() {
    _timer?.cancel();
    _timer = null;
    _pending = null;
    _hasPending = false;
  }

  /// Queues the pending value, if any, behind earlier writes.
  void flush() {
    _timer?.cancel();
    _timer = null;
    if (!_hasPending) return;
    var value = _pending as T;
    discard();
    value = seal?.call(value) ?? value;
    _writes = _writes
        .then((_) => save(value))
        .then(
          (_) {
            if (!_disposed) failed.value = false;
          },
          onError: (Object _) {
            if (_disposed) return;
            failed.value = true;
            onError?.call();
          },
        );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) flush();
  }

  /// Writes the pending value and stops observing; later outcomes are ignored.
  void dispose() {
    flush();
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    failed.dispose();
  }
}
