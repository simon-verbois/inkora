import 'package:dio/dio.dart';

import 'dart:io';

import '../../diagnostics/diagnostic_errors.dart';
import '../../errors/failure_kind.dart';

/// Contains no response body, request, URL or credential-bearing exception.
///
/// [status] and [cause] are bounded, credential-free facts kept for the local
/// diagnostic log; they never reach the user-facing [message].
final class ApiFailure implements Exception, DiagnosticDescribable {
  const ApiFailure(
    this.kind,
    this.message, {
    this.retryAfter,
    this.status,
    this.cause,
  });

  final FailureKind kind;
  final String message;
  final Duration? retryAfter;
  final int? status;
  final String? cause;

  ApiFailure withContext({int? status, String? cause}) => ApiFailure(
    kind,
    message,
    retryAfter: retryAfter,
    status: status ?? this.status,
    cause: cause ?? this.cause,
  );

  @override
  Map<String, Object?> get diagnosticFields => {
    'failure': kind.name,
    'failure_message': message,
    'status': status,
    'cause': cause,
    'retry_after_s': retryAfter?.inSeconds,
  };

  bool get allowsOfflineRestore =>
      kind == FailureKind.transientNetwork ||
      kind == FailureKind.offlineUnavailable ||
      kind == FailureKind.rateLimited;

  static ApiFailure fromDio(DioException error) => _classify(error)
      .withContext(status: error.response?.statusCode, cause: _cause(error));

  static String _cause(DioException error) {
    final inner = error.error;
    final detail = inner == null
        ? ''
        : inner is SocketException && inner.osError != null
        ? '/SocketException(os ${inner.osError!.errorCode})'
        : '/${inner.runtimeType}';
    return '${error.type.name}$detail';
  }

  static ApiFailure _classify(DioException error) {
    final status = error.response?.statusCode;
    final retry = error.response?.headers.value('retry-after');
    Duration? delay;
    final seconds = int.tryParse(retry ?? '');
    if (seconds != null && seconds >= 0) delay = Duration(seconds: seconds);
    if (error.type == DioExceptionType.cancel) {
      return const ApiFailure(FailureKind.cancelled, 'Request cancelled.');
    }
    if (error.error is FormatException || error.error is TypeError) {
      return const ApiFailure(
        FailureKind.corruptContent,
        'Invalid server response.',
      );
    }
    return switch (status) {
      401 => const ApiFailure(
        FailureKind.authentication,
        'Authentication failed. Please sign in again.',
      ),
      403 => const ApiFailure(FailureKind.permission, 'Access denied.'),
      404 => const ApiFailure(FailureKind.notFound, 'Resource unavailable.'),
      429 => ApiFailure(
        FailureKind.rateLimited,
        'Too many requests. Try again later.',
        retryAfter: delay,
      ),
      int s when s >= 500 => ApiFailure(
        FailureKind.transientNetwork,
        'The server is temporarily unavailable.',
        retryAfter: delay,
      ),
      int _ => const ApiFailure(
        FailureKind.serverRejected,
        'The server rejected the request.',
      ),
      _ when error.type == DioExceptionType.badCertificate => const ApiFailure(
        FailureKind.serverRejected,
        'The server TLS certificate could not be verified.',
      ),
      _ => const ApiFailure(
        FailureKind.offlineUnavailable,
        'Unable to reach the server. Check your connection.',
      ),
    };
  }

  @override
  String toString() => message;
}
