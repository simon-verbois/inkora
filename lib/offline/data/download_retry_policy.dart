import 'dart:async';
import 'dart:io';

import '../../core/errors/failure_kind.dart';
import '../../core/network/komga/api_failure.dart';
import '../../core/network/retry_delay.dart';
import '../../reader/domain/reader_manifest.dart';

/// How a failed job run ends: requeued after [retryInMs] (counting
/// [attempt]) or failed with the user-facing [message].
typedef DownloadRetryDecision = ({
  FailureKind? kind,
  bool retryable,
  int attempt,
  int retryInMs,
  String? message,
});

bool isDownloadCancellation(Object error) =>
    (error is ReaderFailure && error.kind == FailureKind.cancelled) ||
    (error is ApiFailure && error.kind == FailureKind.cancelled);

/// Raw transport errors raised while a body streams (reset, TLS, timeout)
/// are as transient as the mapped [ApiFailure] kinds.
FailureKind? downloadFailureKind(Object error) => switch (error) {
  ApiFailure() => error.kind,
  ReaderFailure() => error.kind,
  SocketException() ||
  HttpException() ||
  TlsException() ||
  TimeoutException() => FailureKind.transientNetwork,
  _ => null,
};

/// Pure retry policy of a job run that failed with [error] after [attempt]
/// earlier failures. A preemption (cancellation) is no failure: same attempt,
/// short requeue. Network and rate limits back off exponentially. Anything
/// else, including [FailureKind.serverRejected] (4xx, untrusted TLS), is
/// final until the user retries.
DownloadRetryDecision downloadRetryDecision(Object error, int attempt) {
  final kind = downloadFailureKind(error);
  final retryable =
      kind == FailureKind.cancelled ||
      kind == FailureKind.offlineUnavailable ||
      kind == FailureKind.transientNetwork ||
      kind == FailureKind.rateLimited;
  final next = kind == FailureKind.cancelled ? attempt : attempt + 1;
  return (
    kind: kind,
    retryable: retryable,
    attempt: next,
    retryInMs: retryable
        ? kind == FailureKind.cancelled
              ? preemptedRetryDelay.inMilliseconds
              : retryDelay(next).inMilliseconds
        : 0,
    message: kind == FailureKind.cancelled
        ? null
        : error is FileSystemException
        ? 'Storage unavailable or full. Free space and retry.'
        : error is ReaderFailure
        ? error.message
        : error is ApiFailure
        ? error.message
        : 'Download failed. Retry when ready.',
  );
}
