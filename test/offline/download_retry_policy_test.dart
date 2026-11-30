import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/errors/failure_kind.dart';
import 'package:inkora/core/network/komga/api_failure.dart';
import 'package:inkora/offline/data/download_retry_policy.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';

void main() {
  test('a preemption requeues quickly without counting an attempt', () {
    final decision = downloadRetryDecision(
      const ApiFailure(FailureKind.cancelled, 'Cancelled'),
      3,
    );
    expect(decision.retryable, isTrue);
    expect(decision.attempt, 3);
    expect(decision.retryInMs, 250);
    expect(decision.message, isNull);
    expect(
      isDownloadCancellation(
        const ReaderFailure(FailureKind.cancelled, 'Interrupted'),
      ),
      isTrue,
    );
  });

  test('network failures back off exponentially with a cap', () {
    for (final kind in [
      FailureKind.offlineUnavailable,
      FailureKind.transientNetwork,
      FailureKind.rateLimited,
    ]) {
      final decision = downloadRetryDecision(ApiFailure(kind, 'Later'), 0);
      expect(decision.retryable, isTrue, reason: kind.name);
      expect(decision.attempt, 1);
      expect(decision.retryInMs, 2000);
      expect(decision.message, 'Later');
    }
    expect(
      downloadRetryDecision(
        const ApiFailure(FailureKind.transientNetwork, 'Later'),
        30,
      ).retryInMs,
      256000,
    );
  });

  test('raw transport errors while streaming are transient', () {
    for (final error in [
      const SocketException('reset'),
      const HttpException('closed'),
      const TlsException('bad record'),
      TimeoutException('slow'),
    ]) {
      expect(downloadFailureKind(error), FailureKind.transientNetwork);
      expect(downloadRetryDecision(error, 0).retryable, isTrue);
    }
  });

  test('rejections, corrupt content and storage errors are final', () {
    final rejected = downloadRetryDecision(
      const ApiFailure(
        FailureKind.serverRejected,
        'The server TLS certificate could not be verified.',
      ),
      0,
    );
    expect(rejected.retryable, isFalse);
    expect(rejected.retryInMs, 0);
    expect(
      rejected.message,
      'The server TLS certificate could not be verified.',
    );
    expect(
      downloadRetryDecision(
        const ReaderFailure(FailureKind.corruptContent, 'Book changed.'),
        0,
      ).retryable,
      isFalse,
    );
    final storage = downloadRetryDecision(
      const FileSystemException('No space left'),
      1,
    );
    expect(storage.retryable, isFalse);
    expect(storage.attempt, 2);
    expect(
      storage.message,
      'Storage unavailable or full. Free space and retry.',
    );
    final unknown = downloadRetryDecision(StateError('bug'), 0);
    expect(unknown.kind, isNull);
    expect(unknown.retryable, isFalse);
    expect(unknown.message, 'Download failed. Retry when ready.');
  });
}
