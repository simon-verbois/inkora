import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/diagnostics/diagnostic_redactor.dart';

void main() {
  late DiagnosticRedactor redactor;
  setUp(() {
    redactor = DiagnosticRedactor()
      ..learnServer(Uri.parse('https://komga.example.org:8443/library/'))
      ..learn('alice.reader', 'user')
      ..learn('s3cr3t-Pa55word!', 'redacted')
      ..learn(
        base64Encode(utf8.encode('alice.reader:s3cr3t-Pa55word!')),
        'credentials',
      );
  });

  void expectClean(String input, {List<String> gone = const []}) {
    final output = redactor.redact(input);
    for (final secret in gone) {
      expect(
        output.toLowerCase(),
        isNot(contains(secret.toLowerCase())),
        reason: output,
      );
    }
    // Idempotent: a finished report can be redacted again unchanged.
    expect(redactor.redact(output), output);
  }

  test('learned secrets disappear wherever they occur', () {
    const text =
        "SocketException: Failed host lookup: 'komga.example.org' "
        'user=alice.reader pw s3cr3t-Pa55word! at komga.example.org:8443';
    expectClean(
      text,
      gone: ['komga.example.org', 'alice.reader', 's3cr3t-Pa55word!'],
    );
    expect(redactor.redact(text), contains('<server>'));
  });

  test('URL user info, host, token segments and query values are removed', () {
    final output = redactor.redact(
      'GET https://bob:hunter22@komga.example.org:8443/library/api/v1/books/ABC123XYZ/pages/3?token=abcdef&size=20&name=secretvalue12345 failed',
    );
    expect(output, isNot(contains('hunter22')));
    expect(output, isNot(contains('bob')));
    expect(output, contains('<credentials>@<server>'));
    expect(output, contains('size=20'));
    expect(output, isNot(contains('abcdef')));
    expect(output, isNot(contains('secretvalue12345')));
    expect(output, contains('api/v1/books/ABC123XYZ/pages/3'));
    expectClean(output);
  });

  test('unknown hosts and addresses are generalised', () {
    final output = redactor.redact(
      'connect to https://other.example.net/x, 192.168.1.20:443 and fe80::1ff:fe23:4567:890a failed',
    );
    expect(output, contains('https://<host>/x'));
    expect(output, isNot(contains('192.168')));
    expect(output, isNot(contains('fe80')));
    expectClean(output);
  });

  test('credential headers, schemes and keyed values are removed', () {
    final output = redactor.redact(
      'Authorization: Basic YWxpY2U6cHc=\nX-API-Key: kk_live_0123456789\n'
      'password=hunter2 "apiKey": "abcd-1234" Bearer eyJhbGciOi0123456789 '
      'cookie: SESSION=abc123',
    );
    for (final leaked in [
      'YWxpY2U6cHc',
      'kk_live',
      'hunter2',
      'abcd-1234',
      'eyJhbGciOi',
      'SESSION=abc123',
    ]) {
      expect(output, isNot(contains(leaked)), reason: output);
    }
    expectClean(output);
  });

  test('a JSON login body and an e-mail address are removed', () {
    final output = redactor.redact(
      '{"username":"carol","password":"p@ss w0rd","note":"ok"} contact carol@mail.example.com',
    );
    expect(output, isNot(contains('carol')));
    expect(output, isNot(contains('p@ss')));
    expect(output, contains('"note":"ok"'));
  });

  test('paths, hashes and long opaque tokens are generalised', () {
    final output = redactor.redact(
      'FileSystemException: /data/user/0/dev.inkora.inkora.dev/files/downloads/'
      '${'a1' * 32}/3.part, /storage/emulated/0/Download/x.cbz, '
      '/home/sverbois/Git/inkora/lib/a.dart, key 0123456789abcdef0123456789abcdef01',
    );
    expect(output, contains('<app-data>/files/downloads/<token>/3.part'));
    expect(output, contains('<storage>/Download/x.cbz'));
    expect(output, contains('/home/<user>/Git/inkora'));
    expect(output, isNot(contains('sverbois')));
    expect(output, isNot(contains('0123456789abcdef')));
    expectClean(output);
  });

  test('useful diagnostics survive: ids, codes, durations, stack frames', () {
    const text =
        'book=0DKGYJNB1ABCD page=12 status=503 os_code=104 elapsed_ms=2310 '
        'Connection reset by peer #1 DownloadScheduler._downloadPage '
        '(package:inkora/offline/data/download_scheduler.dart:290:7) '
        'version 2026.48.3 at 13:11:02';
    expect(redactor.redact(text), text);
  });

  test('short learned secrets do not destroy unrelated words', () {
    redactor.learn('al', 'user');
    final output = redactor.redact('metal alpha al end');
    expect(output, 'metal alpha <user> end');
  });

  test('placeholders are never rewritten by a learned secret', () {
    redactor.learn('server', 'user');
    expect(
      redactor.redact('host <server> and server'),
      'host <server> and <user>',
    );
  });

  test('a snapshot reproduces the same redaction in another instance', () {
    final copy = DiagnosticRedactor(redactor.snapshot());
    const text = 'alice.reader at komga.example.org';
    expect(copy.redact(text), redactor.redact(text));
  });
}
