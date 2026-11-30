import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/errors/failure_kind.dart';
import 'package:inkora/core/network/komga/api_failure.dart';

void main() {
  final request = RequestOptions(path: '/api/v2/users/me');
  DioException status(int code) => DioException.badResponse(
    statusCode: code,
    requestOptions: request,
    response: Response<Object?>(requestOptions: request, statusCode: code),
  );

  test('a request timeout is transient; other client errors are final', () {
    expect(ApiFailure.fromDio(status(408)).kind, FailureKind.transientNetwork);
    for (final code in [400, 405, 409, 410, 413, 422]) {
      expect(
        ApiFailure.fromDio(status(code)).kind,
        FailureKind.serverRejected,
        reason: '$code',
      );
    }
    expect(ApiFailure.fromDio(status(429)).kind, FailureKind.rateLimited);
  });

  test(
    'certificate failures are final, other handshake failures transient',
    () {
      final badCertificate = DioException.badCertificate(
        requestOptions: request,
      );
      expect(
        ApiFailure.fromDio(badCertificate).kind,
        FailureKind.serverRejected,
      );
      final rejected = DioException.connectionError(
        requestOptions: request,
        reason: 'handshake',
        error: const HandshakeException(
          'Handshake error in client',
          OSError('CERTIFICATE_VERIFY_FAILED: unable to get local issuer'),
        ),
      );
      final failure = ApiFailure.fromDio(rejected);
      expect(failure.kind, FailureKind.serverRejected);
      expect(
        failure.message,
        'The server TLS certificate could not be verified.',
      );
      final reset = DioException.connectionError(
        requestOptions: request,
        reason: 'handshake',
        error: const HandshakeException(
          'Connection terminated during handshake',
        ),
      );
      expect(ApiFailure.fromDio(reset).kind, FailureKind.offlineUnavailable);
    },
  );
}
