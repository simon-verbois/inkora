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
  void Function(_Native native)? onListen;
  Map<String, Object?>? replay;

  void send(Map<String, Object?> state) => sink!.success({
    'transferId': 'current',
    'version': '2026.50.6',
    ...state,
  });

  void install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_method, (call) async {
      calls.add(call);
      if (call.method == 'cancelDownload') send({'state': 'cancelled'});
      return switch (call.method) {
        'startDownload' => 'current',
        'downloadStatus' => status,
        _ => null,
      };
    });
    messenger.setMockStreamHandler(
      _events,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          expect(arguments, 'current');
          sink = events;
          if (replay case final snapshot?) send(snapshot);
          onListen?.call(this);
        },
        onCancel: (arguments) => sink = null,
      ),
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(_method, null);
      messenger.setMockStreamHandler(_events, null);
    });
  }
}

Future<void> _run({void Function(int, int)? onProgress, CancelToken? cancel}) =>
    const NativeApkDownloader().download(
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
    native.onListen = (n) => scheduleMicrotask(() {
      n.send({'state': 'downloading', 'received': 4, 'total': 10});
      n.send({'state': 'done', 'path': '/cache/updates/b.apk'});
    });
    final progress = <List<int>>[];
    await _run(onProgress: (r, t) => progress.add([r, t]));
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
      native.onListen = (n) => scheduleMicrotask(() => n.send(event));
      await expectLater(
        _run(),
        throwsA(
          isA<ApkDownloadException>().having((e) => e.reason, 'reason', reason),
        ),
      );
    }
  });

  test('cancelling here cancels the service download', () async {
    final native = _Native()..install();
    final cancel = CancelToken();
    native.onListen = (_) => scheduleMicrotask(cancel.cancel);
    await expectLater(
      _run(cancel: cancel),
      throwsA(isA<ApkDownloadException>()),
    );
    expect(
      native.calls.singleWhere((c) => c.method == 'cancelDownload').arguments,
      'current',
    );
  });

  test('accepts a transfer that finished before attaching', () async {
    final native = _Native()..replay = {'state': 'done'};
    native.install();
    final cancel = CancelToken();
    await _run(cancel: cancel);
    cancel.cancel();
    await Future<void>.delayed(Duration.zero);
    expect(native.calls.map((call) => call.method), ['startDownload']);
  });

  test('ignores callbacks from other versions and earlier attempts', () async {
    final native = _Native()..install();
    final attached = Completer<void>();
    native.onListen = (_) => attached.complete();
    final progress = <int>[];
    final operation = _run(onProgress: (received, _) => progress.add(received));
    final result = expectLater(operation, completes);
    await attached.future;
    native.send({'state': 'done', 'version': '2026.50.5'});
    native.send({'state': 'cancelled', 'transferId': 'previous'});
    native.send({'state': 'failed', 'transferId': 'previous'});
    native.send({'state': 'verifying', 'received': 10, 'total': 10});
    native.send({'state': 'done'});
    await result;
    expect(progress, [10]);
  });

  test(
    'a closed event stream ends the wait with a recoverable failure',
    () async {
      final native = _Native()..install();
      native.onListen = (native) => scheduleMicrotask(native.sink!.endOfStream);
      await expectLater(_run(), throwsA(isA<ApkDownloadException>()));
    },
  );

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
