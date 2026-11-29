import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/diagnostics/diagnostic_log.dart';
import 'package:inkora/core/diagnostics/diagnostic_redactor.dart';
import 'package:inkora/core/network/komga/api_failure.dart';
import 'package:inkora/core/network/server_endpoint.dart';
import 'package:inkora/features/connection/domain/session.dart';

import '../../support/connection_fakes.dart';

/// Every failed request leaves a useful, secret-free trace in the local log.
void main() {
  late DiagnosticLog previous, log;

  setUp(() {
    previous = DiagnosticLog.shared;
    log = DiagnosticLog(redactor: DiagnosticRedactor.shared);
    DiagnosticLog.shared = log;
  });
  tearDown(() => DiagnosticLog.shared = previous);

  final endpoint = ServerEndpoint(
    'https://library.private-host.example/komga/',
  );
  final credentials = Credentials.basic('alice.reader', 'pw-Secret-123!');

  String everything() => log.recentForTest
      .map((e) => '${e.event} ${e.fields}')
      .join('\n')
      .toLowerCase();

  void expectNoSecrets() {
    final text = everything();
    for (final secret in [
      'alice.reader',
      'pw-secret-123',
      'private-host',
      'library.private',
      'ywxpy2uucmvhzgvy', // base64("alice.reader…") prefix
    ]) {
      expect(text, isNot(contains(secret)), reason: text);
    }
  }

  test(
    'an HTTP 500 records route, status and the server message, never secrets',
    () async {
      final client = fixtureClient(
        endpoint,
        credentials,
        FixtureAdapter(
          (_) => jsonResponse({
            'message': 'Book alice.reader unavailable at https://library.private-host.example/x',
          }, status: 500),
        ),
      );
      addTearDown(client.close);
      await expectLater(
        client.pages('0DKGYJNB1ABCD'),
        throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 500)),
      );
      final entry = log.recentForTest.singleWhere(
        (e) => e.event == 'request_failed',
      );
      expect(entry.fields['method'], 'GET');
      expect(entry.fields['route'], contains('books/{id}/pages'));
      expect(entry.fields['book'], '0DKGYJNB1ABCD');
      expect(entry.fields['status'], 500);
      expect(entry.fields['failure'], 'transientNetwork');
      expect(entry.fields['content_type'], contains('json'));
      expect(entry.fields['server_message'], contains('unavailable'));
      expectNoSecrets();
    },
  );

  test('a stream that exceeds its budget keeps its cause instead of a generic message', () async {
    final client = fixtureClient(
      endpoint,
      credentials,
      FixtureAdapter(
        (_) => ResponseBody(
          Stream.value(Uint8List(64)),
          200,
          headers: {
            'content-type': ['image/png'],
            'content-length': ['64'],
          },
        ),
      ),
    );
    addTearDown(client.close);
    final file = File('${Directory.systemTemp.path}/inkora-budget-test.part');
    addTearDown(() async {
      if (await file.exists()) await file.delete();
    });
    await expectLater(
      client.pageToFile(
        '0DKGYJNB1ABCD',
        3,
        file,
        cancelToken: CancelToken(),
        maximumBytes: 8,
      ),
      throwsA(
        isA<ApiFailure>().having(
          (e) => e.cause,
          'cause',
          'format: Download exceeds its byte reservation',
        ),
      ),
    );
    final entry = log.recentForTest.singleWhere(
      (e) => e.event == 'request_failed',
    );
    expect(entry.fields['page'], 3);
    expect(entry.fields['cause'], contains('byte reservation'));
  });

  test('a connection reset while a body streams is logged and still reaches the caller', () async {
    final client = fixtureClient(
      endpoint,
      credentials,
      FixtureAdapter(
        (_) => ResponseBody(
          Stream<Uint8List>.error(
            const HttpException(
              'Connection closed while receiving data, uri = https://library.private-host.example/komga/api/v1/books/x',
            ),
          ),
          200,
          headers: {
            'content-type': ['image/png'],
          },
        ),
      ),
    );
    addTearDown(client.close);
    final file = File('${Directory.systemTemp.path}/inkora-reset-test.part');
    addTearDown(() async {
      if (await file.exists()) await file.delete();
    });
    await expectLater(
      client.pageToFile(
        '0DKGYJNB1ABCD',
        0,
        file,
        cancelToken: CancelToken(),
        maximumBytes: 1024,
      ),
      throwsA(isA<HttpException>()),
    );
    final entry = log.recentForTest.singleWhere(
      (e) => e.event == 'request_failed',
    );
    expect(entry.fields['unexpected'], isTrue);
    expect(entry.fields['error_type'], 'HttpException');
    expect(entry.fields['message'], contains('Connection closed'));
    expectNoSecrets();
  });

  test('a cancelled request is not logged as a failure', () async {
    final token = CancelToken()..cancel();
    final client = fixtureClient(
      endpoint,
      credentials,
      FixtureAdapter((_) => jsonResponse({})),
    );
    addTearDown(client.close);
    await expectLater(
      client.pages('0DKGYJNB1ABCD', cancelToken: token),
      throwsA(isA<ApiFailure>()),
    );
    expect(
      log.recentForTest.where((e) => e.event == 'request_failed'),
      isEmpty,
    );
  });
}
