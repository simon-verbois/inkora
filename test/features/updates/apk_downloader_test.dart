import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/features/updates/data/apk_downloader.dart';

const _method = MethodChannel('inkora/app_update');
const _events = EventChannel('inkora/app_update/events');

/// Plays the native service: records the calls and sends the scripted events.
class _Native {
  final calls = <MethodCall>[];
  MockStreamHandlerEventSink? sink;
  Map<String, Object?> status = {'state': 'idle'};
  void Function(_Native native)? onStart;

  void install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_method, (call) async {
      calls.add(call);
      if (call.method == 'startDownload') onStart?.call(this);
      return call.method == 'downloadStatus' ? status : null;
    });
    messenger.setMockStreamHandler(
      _events,
      MockStreamHandler.inline(
        onListen: (arguments, events) => sink = events,
        onCancel: (arguments) => sink = null,
      ),
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(_method, null);
      messenger.setMockStreamHandler(_events, null);
    });
  }
}

Future<void> _run(
  _Native native, {
  void Function(int, int)? onProgress,
  CancelToken? cancel,
}) => const NativeApkDownloader().download(
  url: Uri.parse('https://github.com/x/y/releases/download/a/b.apk'),
  target: File('/cache/updates/b.apk'),
  sha256: 'ab',
  version: '2026.50.6',
  size: 10,
  text: UpdateNotificationText.of(AppStrings('en'), '2026.50.6'),
  onProgress: onProgress,
  cancel: cancel,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('hands the file and its words to the service, and follows it', () async {
    final native = _Native()..install();
    native.onStart = (n) => scheduleMicrotask(() {
      n.sink!.success({'state': 'downloading', 'received': 4, 'total': 10});
      n.sink!.success({'state': 'done', 'path': '/cache/updates/b.apk'});
    });
    final progress = <List<int>>[];
    await _run(native, onProgress: (r, t) => progress.add([r, t]));
    expect(progress, [
      [4, 10],
    ]);
    final start = native.calls.single.arguments as Map;
    expect(start['path'], '/cache/updates/b.apk');
    expect(start['sha256'], 'ab');
    final texts = start['texts'] as Map;
    expect(texts['downloading'], 'Downloading Inkora 2026.50.6');
    expect(texts['readyTitle'], 'Inkora 2026.50.6 is ready to install');
    expect(texts['cancel'], 'Cancel');
    expect(native.sink, isNull, reason: 'stops listening when done');
  });

  test('reports a failure, a bad hash and a cancellation', () async {
    for (final (event, reason) in [
      ({'state': 'failed', 'error': 'network'}, 'network'),
      ({'state': 'failed', 'error': 'verify'}, 'verify'),
      ({'state': 'cancelled'}, 'cancelled'),
    ]) {
      final native = _Native()..install();
      native.onStart = (n) => scheduleMicrotask(() => n.sink!.success(event));
      await expectLater(
        _run(native),
        throwsA(
          isA<ApkDownloadException>().having((e) => e.reason, 'reason', reason),
        ),
      );
    }
  });

  test('cancelling here cancels the service download', () async {
    final native = _Native()..install();
    final cancel = CancelToken();
    native.onStart = (n) => scheduleMicrotask(() async {
      cancel.cancel();
      await Future<void>.delayed(Duration.zero);
      n.sink!.success({'state': 'cancelled'});
    });
    await expectLater(
      _run(native, cancel: cancel),
      throwsA(isA<ApkDownloadException>()),
    );
    expect(native.calls.map((c) => c.method), contains('cancelDownload'));
  });

  test('knows which version the service is still downloading', () async {
    final native = _Native()..install();
    expect(await const NativeApkDownloader().activeVersion(), isNull);
    native.status = {'state': 'downloading', 'version': '2026.50.6'};
    expect(await const NativeApkDownloader().activeVersion(), '2026.50.6');
    native.status = {'state': 'verifying', 'version': '2026.50.6'};
    expect(await const NativeApkDownloader().activeVersion(), '2026.50.6');
    native.status = {'state': 'done', 'version': '2026.50.6'};
    expect(await const NativeApkDownloader().activeVersion(), isNull);
  });

  test('the notification text exists in every language', () {
    for (final code in languageNames.keys) {
      final text = UpdateNotificationText.of(AppStrings(code), '2026.50.6').map;
      expect(text.values, everyElement(isNotEmpty), reason: code);
      if (code != 'en') {
        expect(text['readyText'], isNot('Tap to install.'), reason: code);
      }
    }
  });
}
