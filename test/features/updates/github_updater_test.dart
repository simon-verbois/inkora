import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/features/updates/data/apk_downloader.dart';
import 'package:inkora/features/updates/data/github_updater.dart';

Map<String, dynamic> _release({
  String tag = '2026.50.6',
  bool draft = false,
  bool prerelease = false,
  List<Map<String, Object?>>? assets,
}) => {
  'tag_name': tag,
  'draft': draft,
  'prerelease': prerelease,
  'body': '### Changed\n\n- Something',
  'assets':
      assets ??
      [
        {
          'name': 'dev.inkora.inkora_2026500006.apk',
          'size': 1000,
          'digest': 'sha256:ABCDEF',
          'browser_download_url':
              'https://github.com/simon-verbois/inkora/releases/download/$tag/dev.inkora.inkora_2026500006.apk',
        },
        {
          'name': 'SHA256SUMS',
          'size': 96,
          'browser_download_url':
              'https://github.com/simon-verbois/inkora/releases/download/$tag/SHA256SUMS',
        },
      ],
};

void main() {
  test('calendar versions compare like the Android version code', () {
    expect(versionCode('2026.50.5'), 2026500005);
    expect(versionCode('2026.50.6'), greaterThan(versionCode('2026.50.5')!));
    expect(versionCode('2027.1.1'), greaterThan(versionCode('2026.53.9')!));
    expect(versionCode('2026.49.10'), greaterThan(versionCode('2026.49.9')!));
    expect(versionCode('v2026.49.22'), isNull);
    expect(versionCode('0.1.0'), isNull);
    expect(versionCode('2026.54.1'), isNull);
  });

  test('reads the APK, its hash and the checksums from a release', () {
    final release = GithubUpdater().parse(_release());
    expect(release, isNotNull);
    expect(release!.version, '2026.50.6');
    expect(release.apkName, 'dev.inkora.inkora_2026500006.apk');
    expect(release.sha256, 'abcdef');
    expect(release.size, 1000);
    expect(release.checksumsUrl?.path, endsWith('/SHA256SUMS'));
    expect(release.notes, contains('Something'));
  });

  test('ignores drafts, prereleases, odd tags and foreign downloads', () {
    final updater = GithubUpdater();
    expect(updater.parse(_release(draft: true)), isNull);
    expect(updater.parse(_release(prerelease: true)), isNull);
    expect(updater.parse(_release(tag: 'nightly')), isNull);
    expect(updater.parse(_release(assets: const [])), isNull);
    expect(
      updater.parse(
        _release(
          assets: [
            {
              'name': 'dev.inkora.inkora_2026500006.apk',
              'browser_download_url':
                  'https://example.com/dev.inkora.inkora_2026500006.apk',
            },
          ],
        ),
      ),
      isNull,
    );
    expect(
      updater.parse(
        _release(
          assets: [
            {
              'name': 'other.apk',
              'browser_download_url': 'https://github.com/simon-verbois/inkora/releases/download/2026.50.6/other.apk',
            },
          ],
        ),
      ),
      isNull,
    );
  });

  group('download', () {
    late HttpServer server;
    late Directory temp;
    var requests = 0;
    final bytes = List<int>.generate(5000, (i) => i % 251);

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      // The test binding refuses real HTTP; this one talks to a local server.
      HttpOverrides.global = null;
      temp = Directory.systemTemp.createTempSync('inkora-update-');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => temp.path,
          );
      requests = 0;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requests++;
        request.response.add(bytes);
        await request.response.close();
      });
    });
    tearDown(() async {
      await server.close(force: true);
      temp.deleteSync(recursive: true);
    });

    AppRelease release(String? hash, {Uri? checksums}) => AppRelease(
      version: '2026.50.6',
      notes: '',
      apkName: 'dev.inkora.inkora_2026500006.apk',
      apkUrl: Uri.parse('http://127.0.0.1:${server.port}/a.apk'),
      size: bytes.length,
      sha256: hash,
      checksumsUrl: checksums,
    );

    test('keeps a file whose hash matches and reuses it next time', () async {
      final hash = sha256.convert(bytes).toString();
      final progress = <int>[];
      final file = await GithubUpdater().download(
        release(hash),
        onProgress: (received, _) => progress.add(received),
      );
      expect(file.readAsBytesSync(), bytes);
      expect(file.parent.path, endsWith('/updates'));
      expect(progress.last, bytes.length);
      await GithubUpdater().download(release(hash));
      expect(requests, 1);
    });

    test('deletes a file whose hash does not match', () async {
      await expectLater(
        GithubUpdater().download(release('00' * 32)),
        throwsA(
          isA<UpdateException>().having((e) => e.message, 'message', 'verify'),
        ),
      );
      expect(Directory('${temp.path}/updates').listSync(), isEmpty);
    });

    test('refuses a download with no published hash', () async {
      await expectLater(
        GithubUpdater().download(release(null)),
        throwsA(
          isA<UpdateException>().having((e) => e.message, 'message', 'verify'),
        ),
      );
      expect(requests, 0);
    });

    test('reads the hash from SHA256SUMS, listed as ./name', () async {
      final hash = sha256.convert(bytes).toString();
      final server2 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server2.close(force: true));
      server2.listen((request) async {
        request.response.write(
          '${'1' * 64}  ./VERSION\n$hash  ./dev.inkora.inkora_2026500006.apk\n',
        );
        await request.response.close();
      });
      final file = await GithubUpdater().download(
        release(
          null,
          checksums: Uri.parse('http://127.0.0.1:${server2.port}/SHA256SUMS'),
        ),
      );
      expect(file.readAsBytesSync(), bytes);
    });

    test('removes the files of older downloads', () async {
      final folder = Directory('${temp.path}/updates')..createSync();
      File('${folder.path}/dev.inkora.inkora_1.apk').writeAsStringSync('old');
      await GithubUpdater().download(release(sha256.convert(bytes).toString()));
      expect(folder.listSync().map((e) => e.path.split('/').last), [
        'dev.inkora.inkora_2026500006.apk',
      ]);
    });
  });

  group('download through the native service', () {
    late Directory temp;
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      temp = Directory.systemTemp.createTempSync('inkora-update-native-');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => temp.path,
          );
    });
    tearDown(() => temp.deleteSync(recursive: true));

    final release = AppRelease(
      version: '2026.50.6',
      notes: '',
      apkName: 'dev.inkora.inkora_2026500006.apk',
      apkUrl: Uri.parse('https://github.com/x/y/releases/download/a/b.apk'),
      size: 10,
      sha256: 'ab',
    );

    test(
      'leaves partial files alone until the native service accepts ownership',
      () async {
        final folder = Directory('${temp.path}/updates')..createSync();
        File('${folder.path}/${release.apkName}.part')
            .writeAsStringSync('half');
        File('${folder.path}/dev.inkora.inkora_1.apk.part')
            .writeAsStringSync('x');
        final downloader = _FakeDownloader();
        final file = await GithubUpdater(downloader: downloader)
            .download(release);
        expect(downloader.sha256, 'ab');
        expect(downloader.target?.path, file.path);
        expect(file.path, '${folder.path}/${release.apkName}');
        expect(
          folder.listSync().map((e) => e.path.split('/').last),
          unorderedEquals([
            '${release.apkName}.part',
            'dev.inkora.inkora_1.apk.part',
          ]),
        );
      },
    );

    test('turns the service failures into update failures', () async {
      for (final (reason, expected) in [
        ('verify', 'verify'),
        ('cancelled', 'cancelled'),
        ('network', 'network'),
        ('anything else', 'network'),
      ]) {
        await expectLater(
          GithubUpdater(downloader: _FakeDownloader(fail: reason))
              .download(release),
          throwsA(
            isA<UpdateException>().having(
              (e) => e.message,
              'message',
              expected,
            ),
          ),
        );
      }
    });
  });
}

class _FakeDownloader implements ApkDownloader {
  _FakeDownloader({this.fail});
  final String? fail;
  String? sha256;
  File? target;
  @override
  Future<void> download({
    required Uri url,
    required File target,
    required String sha256,
    required String version,
    required int size,
    required UpdateNotificationText text,
    void Function(int received, int total)? onProgress,
    CancelToken? cancel,
  }) async {
    this.sha256 = sha256;
    this.target = target;
    if (fail != null) throw ApkDownloadException(fail!);
  }

  @override
  Future<String?> activeVersion() async => null;
}
