import 'dart:io';

import 'package:flutter/services.dart';

/// Hands a downloaded APK to the Android package installer. The native side
/// only accepts a file from the app's `updates` cache folder whose package is
/// the running app, so a development build can never replace the installed one.
class ApkInstaller {
  const ApkInstaller();

  static const _channel = MethodChannel('inkora/app_update');

  /// Returns `false` when Android first needs the user to allow installing apps
  /// from Inkora (the system settings screen is opened for that); the caller
  /// offers to try again. Throws [PlatformException] when the install cannot
  /// be started.
  Future<bool> install(File file) async {
    if (!Platform.isAndroid) return false;
    final result = await _channel.invokeMethod<String>('installApk', {
      'path': file.path,
    });
    return result == 'started';
  }
}
