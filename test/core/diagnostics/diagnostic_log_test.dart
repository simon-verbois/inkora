import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/diagnostics/diagnostic_entry.dart';
import 'package:inkora/core/diagnostics/diagnostic_errors.dart';
import 'package:inkora/core/diagnostics/diagnostic_log.dart';
import 'package:inkora/core/diagnostics/diagnostic_redactor.dart';
import 'package:inkora/core/diagnostics/diagnostic_route.dart';

void main() {
  late Directory directory;
  late DiagnosticRedactor redactor;
  late DiagnosticLog log;
  var now = 1764421862000;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('inkora-diagnostics-');
    redactor = DiagnosticRedactor()
      ..learnServer(Uri.parse('https://komga.example.org/'))
      ..learn('alice', 'user')
      ..learn('hunter2hunter2', 'redacted');
    log = DiagnosticLog(
      redactor: redactor,
      maximumFileBytes: 2000,
      clock: () => now += 5,
    );
    await log.attach(directory);
  });
  tearDown(() async {
    await log.flush();
    await directory.delete(recursive: true);
  });

  test(
    'records redacted, bounded fields and persists them as JSON lines',
    () async {
      log.warning(
        'download',
        'page_failed',
        fields: {
          'book': '0DKGYJNB1ABCD',
          'page': 7,
          'elapsed': const Duration(milliseconds: 1200),
          'detail':
              'GET https://alice:hunter2hunter2@komga.example.org/a failed',
          'long': 'x' * 900,
          'Bad Key': 'dropped',
          'nothing': null,
        },
      );
      final entries = await log.entries();
      expect(entries, hasLength(1));
      final fields = entries.single.fields;
      expect(fields['page'], 7);
      expect(fields['elapsed'], 1200);
      expect(fields['detail'], 'GET https://<credentials>@<server>/a failed');
      expect((fields['long']! as String).length, lessThanOrEqualTo(401));
      expect(fields.containsKey('Bad Key'), isFalse);
      expect(
        File('${directory.path}/log.0.jsonl').readAsStringSync(),
        isNot(contains('hunter2')),
      );
    },
  );

  test('rotates by size and keeps a bounded number of files', () async {
    for (var i = 0; i < 300; i++) {
      log.info('download', 'page_done', fields: {'page': i, 'pad': 'p' * 40});
      if (i % 20 == 0) await log.flush();
    }
    await log.flush();
    final files = directory
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jsonl'))
        .toList();
    expect(files.length, lessThanOrEqualTo(DiagnosticLog.fileCount));
    for (final file in files) {
      expect(file.lengthSync(), lessThan(2000 + 400));
    }
    final entries = await log.entries();
    expect(entries.last.fields['page'], 299, reason: 'newest entry kept');
    expect(entries.length, lessThan(300), reason: 'oldest entries rotated out');
    final pages = [for (final e in entries) e.fields['page']! as int];
    expect(pages, [...pages]..sort(), reason: 'oldest first across files');
  });

  test('filters by book and limits to the newest entries', () async {
    for (var i = 0; i < 6; i++) {
      log.info(
        'download',
        'page_done',
        fields: {'book': i.isEven ? 'A' : 'B', 'page': i},
      );
    }
    final a = await log.entries(book: 'A');
    expect(a.map((e) => e.fields['page']), [0, 2, 4]);
    final last = await log.entries(book: 'A', limit: 2);
    expect(last.map((e) => e.fields['page']), [2, 4]);
  });

  test('skips a damaged line left by an interrupted write', () async {
    log.info('app', 'one');
    await log.flush();
    File('${directory.path}/log.0.jsonl')
        .writeAsStringSync('{"t":1,"c":"x","e"', mode: FileMode.append);
    final restarted = DiagnosticLog(redactor: redactor);
    await restarted.attach(directory);
    restarted.info('app', 'two');
    expect((await restarted.entries()).map((e) => e.event), ['one', 'two']);
  });

  test(
    'export lists failures first, hides titles by default and stays redacted',
    () async {
      log.info(
        'download',
        'enqueued',
        fields: {'book': 'B1', 'title': 'Secret Volume 3'},
      );
      log.warning(
        'download',
        'page_failed',
        fields: {
          'book': 'B1',
          'page': 4,
          'status': 500,
          'stage': 'pages',
          'message': 'alice at komga.example.org',
        },
      );
      log.error(
        'download',
        'job_failed',
        fields: {'book': 'B1', 'stage': 'pages'},
        error: const FormatException('Download exceeds its byte reservation'),
        stackTrace: StackTrace.current,
      );
      final text = await log.export(
        appVersion: '2026.1.0',
        environment: {'Platform': 'test'},
      );
      expect(text, contains('Downloads with failures'));
      expect(text, contains('book=B1 failed_jobs=1 failed_pages=1'));
      expect(text, contains('status=500'));
      expect(text, isNot(contains('Secret Volume 3')));
      expect(text, isNot(contains('alice')));
      expect(text, isNot(contains('komga.example.org')));
      final withTitles = await log.export(
        appVersion: '2026.1.0',
        includeTitles: true,
      );
      expect(withTitles, contains('Secret Volume 3'));
      final scoped = await log.export(appVersion: '2026.1.0', book: 'B1');
      expect(scoped, contains('Book: B1'));
    },
  );

  test('clear removes events and a disabled log records nothing', () async {
    log.info('app', 'start');
    await log.clear();
    expect(await log.entries(), isEmpty);
    await log.setEnabled(false);
    log.info('app', 'ignored');
    expect((await log.entries()).map((e) => e.event), ['recording_disabled']);
    // The choice survives a restart.
    final restarted = DiagnosticLog(redactor: redactor);
    await restarted.attach(directory);
    expect(restarted.enabled, isFalse);
    await restarted.setEnabled(true);
    final again = DiagnosticLog(redactor: redactor);
    await again.attach(directory);
    expect(again.enabled, isTrue);
  });

  test('recording can be off until the user turns it on', () async {
    final fresh = await Directory.systemTemp.createTemp('inkora-diagnostics-');
    addTearDown(() => fresh.delete(recursive: true));
    final off = DiagnosticLog(redactor: redactor);
    off.info('app', 'early');
    await off.attach(fresh, recordByDefault: false);
    expect(off.enabled, isFalse);
    off.info('app', 'ignored');
    expect(await off.entries(), isEmpty);
    await off.setEnabled(true);
    final restarted = DiagnosticLog(redactor: redactor);
    await restarted.attach(fresh, recordByDefault: false);
    expect(restarted.enabled, isTrue);
    await restarted.setEnabled(false);
    final again = DiagnosticLog(redactor: redactor);
    await again.attach(fresh);
    expect(again.enabled, isFalse);
  });

  test('a marker left by an earlier version still reads as off', () async {
    final legacy = await Directory.systemTemp.createTemp('inkora-diagnostics-');
    addTearDown(() => legacy.delete(recursive: true));
    await File('${legacy.path}/disabled').writeAsString('');
    final old = DiagnosticLog(redactor: redactor);
    await old.attach(legacy);
    expect(old.enabled, isFalse);
  });

  test('entries recorded before attach are written once attached', () async {
    final early = DiagnosticLog(redactor: redactor);
    early.info('app', 'early');
    final second = await Directory.systemTemp.createTemp('inkora-diagnostics-');
    addTearDown(() => second.delete(recursive: true));
    await early.attach(second);
    expect((await early.entries()).map((e) => e.event), ['early']);
  });

  test('a burst is rate limited and reported', () async {
    final burst = DiagnosticLog(redactor: redactor, clock: () => 1000);
    for (var i = 0; i < 500; i++) {
      burst.info('app', 'spam');
    }
    final entries = await burst.entries();
    expect(entries.length, 200);
  });

  test('describeError reads facts without exposing URLs or bodies', () {
    final dio = DioException(
      requestOptions: RequestOptions(
        path: 'https://alice:pw@komga.example.org/secret?token=abc',
      ),
      response: Response(
        requestOptions: RequestOptions(path: 'x'),
        statusCode: 502,
        data: 'body with hunter2hunter2',
      ),
      type: DioExceptionType.badResponse,
      error: const SocketException(
        'Connection reset',
        osError: OSError('Connection reset by peer', 104),
      ),
    );
    final fields = describeError(dio);
    expect(fields['status'], 502);
    expect(fields['dio_type'], 'badResponse');
    expect(fields['os_code'], 104);
    expect(fields.values.join(' '), isNot(contains('hunter2')));
    expect(fields.values.join(' '), isNot(contains('token=abc')));
    final fs = describeError(
      const FileSystemException(
        'Cannot write',
        '/data/user/0/app/files/downloads/aaa/3.part',
        OSError('No space left on device', 28),
      ),
    );
    expect(fs['os_code'], 28);
    expect(fs['file'], 'aaa/3.part');
  });

  test('routes keep the endpoint shape, book and zero-based page', () {
    final page = describeRoute('api/v1/books/0DKGYJNB1ABCD/pages/7?x=1');
    expect(page.route, 'api/v1/books/{id}/pages/{n}');
    expect(page.book, '0DKGYJNB1ABCD');
    expect(page.page, 6);
    expect(describeRoute('api/v2/users/me').route, 'api/v2/users/me');
    expect(
      describeRoute('api/v1/books/ABCDEFGHIJKLM/file').book,
      'ABCDEFGHIJKLM',
    );
  });

  test('a damaged entry is not parsed', () {
    expect(DiagnosticEntry.parse('not json'), isNull);
    expect(DiagnosticEntry.parse('{"t":"x"}'), isNull);
    expect(DiagnosticEntry.parse('[]'), isNull);
  });
}
