import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/features/library/data/website_icon_repository.dart';

final _png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4, 5]);

void main() {
  late Directory directory;
  var clock = DateTime(2026, 12, 8);
  final requests = <Uri>[];
  Uint8List? Function(Uri) answer = (_) => _png;
  late WebsiteIconRepository repository;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('inkora-icons-');
    clock = DateTime(2026, 12, 8);
    requests.clear();
    answer = (_) => _png;
    repository = WebsiteIconRepository(
      directory,
      now: () => clock,
      fetch: (uri, {page = false}) async {
        requests.add(uri);
        return answer(uri);
      },
    );
  });
  tearDown(() => directory.delete(recursive: true));

  Future<void> age(String name, Duration by) async {
    final file = File('${directory.path}/$name');
    await file.setLastModified(DateTime.now().subtract(by));
  }

  test('only public https site names are contacted', () {
    expect(
      WebsiteIconRepository.hostOf('https://Books.Google.com/x?id=1'),
      'books.google.com',
    );
    for (final url in [
      'http://example.test',
      'https://192.168.1.4/',
      'https://localhost/',
      'https://nas.local/',
      'https://intranet/',
      'not a url',
    ]) {
      expect(WebsiteIconRepository.hostOf(url), isNull, reason: url);
    }
  });

  test('asks the site itself once, then serves the cached icon', () async {
    expect(await repository.load('example.test'), _png);
    expect(requests.map((uri) => uri.toString()), [
      'https://example.test/',
      'https://example.test/favicon.ico',
    ]);
    final second = WebsiteIconRepository(
      directory,
      fetch: (uri, {page = false}) async =>
          fail('cached icons are not fetched again'),
    );
    expect(await second.load('example.test'), _png);
  });

  test('a site without an icon is remembered for a few days', () async {
    answer = (_) => null;
    expect(await repository.load('example.test'), isNull);
    final again = WebsiteIconRepository(
      directory,
      fetch: (uri, {page = false}) async =>
          fail('a recent miss is not retried'),
    );
    expect(await again.load('example.test'), isNull);
    // Retried once the miss is old.
    await age('example.test.none', WebsiteIconRepository.missingFor * 2);
    answer = (_) => _png;
    final later = WebsiteIconRepository(
      directory,
      fetch: (uri, {page = false}) async => _png,
    );
    expect(await later.load('example.test'), _png);
  });

  test('anything that is not a small image is discarded', () async {
    answer = (_) => Uint8List.fromList('<html>challenge</html>'.codeUnits);
    expect(await repository.load('html.test'), isNull);
    answer = (_) => Uint8List.fromList([
      0x89,
      0x50,
      0x4E,
      0x47,
      ...List.filled(WebsiteIconRepository.maxBytes, 0),
    ]);
    expect(await repository.load('huge.test'), isNull);
  });

  test('offline keeps the stale icon and does not cache a miss', () async {
    await repository.load('example.test');
    await age('example.test.icon', WebsiteIconRepository.freshFor * 2);
    final offline = WebsiteIconRepository(
      directory,
      fetch: (uri, {page = false}) async =>
          throw const SocketException('offline'),
    );
    expect(await offline.load('example.test'), _png);
    final fresh = WebsiteIconRepository(
      directory,
      fetch: (uri, {page = false}) async =>
          throw const SocketException('offline'),
    );
    expect(await fresh.load('other.test'), isNull);
    expect(File('${directory.path}/other.test.none').existsSync(), isFalse);
  });

  test('simultaneous requests share one fetch', () async {
    await Future.wait([
      repository.load('example.test'),
      repository.load('example.test'),
    ]);
    expect(requests, hasLength(2));
  });

  test('prefers the largest icon the home page declares', () async {
    final touch = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 9, 9, 9, 9]);
    answer = (uri) => switch (uri.path) {
      '/' => Uint8List.fromList(
        '''<html><head>
        <link rel="icon" href="/small.png" sizes="16x16">
        <link rel="apple-touch-icon" href="/touch.png">
        <link rel="mask-icon" href="/mask.svg">
        <link rel="icon" href="/vector.svg">
        <link rel="icon" href="http://insecure.test/x.png">
        </head></html>'''
            .codeUnits,
      ),
      '/touch.png' => touch,
      _ => _png,
    };
    expect(await repository.load('example.test'), touch);
    expect(requests.map((uri) => uri.path), ['/', '/touch.png']);
  });

  test('lists declared icons best first and only over https', () {
    final links = WebsiteIconRepository.iconLinks(
      '''<link rel="shortcut icon" href="favicon.ico">
      <link rel='icon' type='image/png' sizes='48x48' href='icons/48.png'>
      <link rel="apple-touch-icon-precomposed" href="https://cdn.example.test/t.png">
      <link rel="icon" href="//static.example.test/a.png">
      <link rel="stylesheet" href="/site.css">
      <link rel="icon" href="http://example.test/plain.png">''',
      Uri.parse('https://example.test/books/'),
    );
    expect(links.map((uri) => uri.toString()), [
      'https://cdn.example.test/t.png',
      'https://example.test/books/icons/48.png',
      'https://static.example.test/a.png',
      'https://example.test/books/favicon.ico',
    ]);
  });
}
