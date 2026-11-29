import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/diagnostics/diagnostic_entry.dart';
import 'package:inkora/core/diagnostics/diagnostic_log.dart';
import 'package:inkora/core/diagnostics/diagnostic_redactor.dart';
import 'package:inkora/core/errors/failure_kind.dart';
import 'package:inkora/core/network/komga/api_failure.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/offline/data/download_scheduler.dart';
import 'package:inkora/offline/data/download_store.dart';
import 'package:inkora/reader/data/page_network_gate.dart';
import 'package:inkora/reader/data/reader_asset_store.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';

import '../support/reader_fakes.dart';

/// What the diagnostic log records while downloads succeed, retry and fail,
/// and that none of it contains the account's identifiers.
void main() {
  late Directory root;
  late AppDatabase database;
  late ReaderAssetStore assets;
  late DownloadStore store;
  late DownloadScheduler scheduler;
  late DiagnosticLog log;
  late ReaderManifest manifest;
  late DownloadTransfer transport;

  Future<({String mediaType, int byteLength})> succeed(
    ReaderManifest manifest,
    int page,
    File file,
    CancelToken token,
    int budget,
  ) async {
    await file.writeAsBytes(fixtureRaster, flush: true);
    return (mediaType: 'image/png', byteLength: fixtureRaster.length);
  }

  List<DiagnosticEntry> events(String name) => [
    for (final entry in log.recentForTest)
      if (entry.event == name) entry,
  ];

  setUp(() async {
    root = await Directory.systemTemp.createTemp('inkora-download-diag-');
    database = AppDatabase(NativeDatabase(File('${root.path}/state.sqlite')));
    assets = ReaderAssetStore(
      database,
      Directory('${root.path}/cache'),
      Directory('${root.path}/downloads'),
    );
    store = DownloadStore(
      database,
      'reader-account',
      Directory('${root.path}/staging'),
    );
    manifest = readerManifest();
    transport = succeed;
    final redactor = DiagnosticRedactor()
      ..learnServer(Uri.parse('https://komga.example.org/'));
    log = DiagnosticLog(redactor: redactor);
    scheduler = DownloadScheduler(
      store,
      assets,
      PageNetworkGate(),
      loadManifest: (_, _) async => manifest,
      transfer: (m, p, f, t, b) => transport(m, p, f, t, b),
      isCurrent: () => true,
      diagnostics: log,
    );
  });
  tearDown(() async {
    scheduler.close();
    await scheduler.idle;
    await assets.idle;
    await database.close();
    await root.delete(recursive: true);
  });

  test('a successful download records start, totals and throughput', () async {
    await scheduler.enqueue(manifest.bookId);
    await scheduler.idle;
    expect(events('enqueued'), hasLength(1));
    expect(events('enqueued').single.fields['pages'], 4);
    expect(events('job_started').single.fields['missing'], 4);
    final done = events('job_completed').single.fields;
    expect(done['fetched_pages'], 4);
    expect(done['bytes'], fixtureRaster.length * 4);
    expect(done['page_failures'], 0);
    expect(events('job_failed'), isEmpty);
  });

  test('an HTTP 500 on one page is logged with page, status and stage, then retried', () async {
    transport = (m, p, f, t, b) async {
      if (p == 2) {
        throw const ApiFailure(
          FailureKind.transientNetwork,
          'The server is temporarily unavailable.',
          status: 500,
          cause: 'badResponse',
        );
      }
      return succeed(m, p, f, t, b);
    };
    await scheduler.enqueue(manifest.bookId);
    await scheduler.idle;
    final page = events('page_failed').single.fields;
    expect(page['page'], 2);
    expect(page['status'], 500);
    expect(page['failure'], 'transientNetwork');
    expect(page['book'], manifest.bookId);
    final retry = events('job_retry').single.fields;
    expect(retry['stage'], 'pages');
    expect(retry['attempt'], 1);
    expect(retry['retry_in_s'], 2);
    expect(retry['page_failures'], 1);
    expect(events('job_failed'), isEmpty);
  });

  test(
    'a connection reset while streaming is retried, not failed for good',
    () async {
      transport = (m, p, f, t, b) async {
        throw const HttpException('Connection closed while receiving data');
      };
      final id = await scheduler.enqueue(manifest.bookId);
      await scheduler.idle;
      final job = (await store.job(id))!;
      expect(job.state, DownloadState.queued, reason: 'transient, will retry');
      expect(job.attempt, 1);
      expect(events('page_failed').first.fields['error_type'], 'HttpException');
      expect(events('job_retry'), hasLength(1));
    },
  );

  test('a corrupt response fails permanently with its cause and the stored message', () async {
    transport = (m, p, f, t, b) async {
      throw const ApiFailure(
        FailureKind.corruptContent,
        'Invalid server response.',
        cause: 'format: Download exceeds its byte reservation',
      );
    };
    final id = await scheduler.enqueue(manifest.bookId);
    await scheduler.idle;
    expect((await store.job(id))!.state, DownloadState.failed);
    final failed = events('job_failed').single;
    expect(failed.level, LogLevel.error);
    expect(
      failed.fields['cause'],
      'format: Download exceeds its byte reservation',
    );
    expect(failed.fields['shown'], 'Invalid server response.');
    expect(
      failed.fields.containsKey('stack'),
      isFalse,
      reason: 'typed failure',
    );
  });

  test('a full disk records the OS error code', () async {
    transport = (m, p, f, t, b) async {
      throw const FileSystemException(
        'Cannot write',
        '/data/user/0/dev.inkora.inkora.dev/files/staging/x/1.part',
        OSError('No space left on device', 28),
      );
    };
    await scheduler.enqueue(manifest.bookId);
    await scheduler.idle;
    final failed = events('job_failed').single.fields;
    expect(failed['os_code'], 28);
    expect(failed['stack'], isNotNull, reason: 'untyped errors keep a stack');
    expect(failed['file'], isNot(contains('dev.inkora')));
  });

  test('a refused enqueue is logged even though no job exists', () async {
    store.quota = 1;
    await expectLater(
      scheduler.enqueue(manifest.bookId),
      throwsA(isA<FileSystemException>()),
    );
    final failed = events('enqueue_failed').single.fields;
    expect(failed['stage'], 'admission');
    expect(failed['quota_bytes'], 1);
    expect(failed['pages'], 4);
    expect(failed['message'], 'Download quota exceeded');
    expect(await store.jobs(), isEmpty);
  });

  test('user actions and a failed manifest load are recorded', () async {
    final id = await scheduler.enqueue(manifest.bookId);
    await scheduler.idle;
    await scheduler.cancel(id);
    expect(events('cancelled_by_user').single.fields['book'], manifest.bookId);
    final failing = DownloadScheduler(
      store,
      assets,
      PageNetworkGate(),
      loadManifest: (_, _) async => throw const ApiFailure(
        FailureKind.notFound,
        'Resource unavailable.',
        status: 404,
      ),
      transfer: (m, p, f, t, b) => transport(m, p, f, t, b),
      isCurrent: () => true,
      diagnostics: log,
    );
    addTearDown(failing.close);
    await expectLater(
      failing.enqueue('missing-book'),
      throwsA(isA<ApiFailure>()),
    );
    final failed = events('enqueue_failed').single.fields;
    expect(failed['stage'], 'manifest');
    expect(failed['status'], 404);
  });
}
