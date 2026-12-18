import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

import '../../../app/l10n/app_strings.dart';

/// The words of the update download's notifications, in the language the app
/// uses. The native service shows them after the screens are gone, so they are
/// handed over when the download starts.
final class UpdateNotificationText {
  const UpdateNotificationText(this.map);

  factory UpdateNotificationText.of(AppStrings strings, String version) =>
      UpdateNotificationText({
        'channelProgress': strings.text('Update download'),
        'channelResult': strings.text('Update ready'),
        'downloading': strings.text('Downloading Inkora {0}', [version]),
        'verifying': strings.text('Verifying the download…'),
        'cancel': strings.text('Cancel'),
        'readyTitle': strings.text('Inkora {0} is ready to install', [version]),
        'readyText': strings.text('Tap to install.'),
        'failedTitle': strings.text(
          'The Inkora update could not be downloaded',
        ),
        'failedText': strings.text('Open Inkora to try again.'),
      });

  final Map<String, String> map;
}

/// A failure of the native download. `verify` means the file did not match its
/// published hash and was deleted; anything else is `network`.
class ApkDownloadException implements Exception {
  const ApkDownloadException(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

/// Downloads the update's APK in a way that outlives the app's screens. The
/// native side keeps a foreground service with a progress notification, resumes
/// an interrupted file, checks its SHA-256 and only then gives it its final name.
abstract interface class ApkDownloader {
  /// Completes once [target] is complete and verified. Throws
  /// [ApkDownloadException], or [ApkDownloadException] `cancelled` when the user
  /// cancelled (here or from the notification).
  Future<void> download({
    required Uri url,
    required File target,
    required String sha256,
    required String version,
    required int size,
    required UpdateNotificationText text,
    void Function(int received, int total)? onProgress,
    CancelToken? cancel,
  });

  /// The version being downloaded right now, or null when nothing is.
  Future<String?> activeVersion();
}

/// The Android implementation (`UpdateDownloadService`).
class NativeApkDownloader implements ApkDownloader {
  const NativeApkDownloader();

  static const _method = MethodChannel('inkora/app_update');
  static const _events = EventChannel('inkora/app_update/events');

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
    if (cancel?.isCancelled ?? false) {
      throw const ApkDownloadException('cancelled');
    }
    final transferId = await _method.invokeMethod<String>('startDownload', {
      'url': url.toString(),
      'path': target.path,
      'sha256': sha256,
      'version': version,
      'size': size,
      'texts': text.map,
    });
    if (transferId == null) throw const ApkDownloadException('network');

    final finished = Completer<void>();
    void fail(Object error, [StackTrace? stack]) {
      if (!finished.isCompleted) finished.completeError(error, stack);
    }

    // The native stream replays the last state when attached. Fast transfers
    // and a resumed app can therefore see a terminal event published earlier.
    final events = _events
        .receiveBroadcastStream(transferId)
        .listen(
          (event) {
            if (event is! Map ||
                finished.isCompleted ||
                event['transferId'] != transferId ||
                event['version'] != version) {
              return;
            }
            switch (event['state']) {
              case 'downloading':
              case 'verifying':
                final received = event['received'];
                final total = event['total'];
                if (received is num && total is num) {
                  onProgress?.call(received.toInt(), total.toInt());
                }
              case 'done':
                finished.complete();
              case 'cancelled':
                fail(const ApkDownloadException('cancelled'));
              case 'failed':
                fail(ApkDownloadException('${event['error'] ?? 'network'}'));
            }
          },
          onError: fail,
          onDone: () => fail(const ApkDownloadException('network')),
        );
    unawaited(
      cancel?.whenCancel.then((_) async {
        if (finished.isCompleted) return;
        try {
          await _method.invokeMethod<void>('cancelDownload', transferId);
        } on PlatformException catch (error, stack) {
          fail(error, stack);
        } on MissingPluginException catch (error, stack) {
          fail(error, stack);
        }
      }),
    );
    try {
      await finished.future;
    } finally {
      await events.cancel();
    }
  }

  @override
  Future<String?> activeVersion() async {
    final status = await _method.invokeMapMethod<String, Object?>(
      'downloadStatus',
    );
    final state = status?['state'];
    if (state != 'downloading' && state != 'verifying') return null;
    return status?['version'] as String?;
  }
}
