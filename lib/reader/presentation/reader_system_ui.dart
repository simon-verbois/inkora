import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Opaque claim on the reader system bars. Only the current owner may change
/// or restore them, so a replaced reader cannot undo its successor.
final class ReaderSystemUiOwner {
  ReaderSystemUiOwner._();
}

/// Keep the status bar visible; immersive reading hides only navigation.
/// Reader-only system bars; never changes the application's SDK or theme.
abstract final class ReaderSystemUi {
  static const channel = MethodChannel('inkora/reader_system_ui');

  static ReaderSystemUiOwner? _owner;

  /// Starts a reader's ownership. Route replacement mounts the next reader
  /// before the previous one is disposed; the newest owner wins.
  static ReaderSystemUiOwner acquire(bool immersive) {
    final owner = ReaderSystemUiOwner._();
    reacquire(owner, immersive);
    return owner;
  }

  /// Makes [owner] current again, e.g. when its route returns to the top.
  static void reacquire(ReaderSystemUiOwner owner, bool immersive) {
    _owner = owner;
    unawaited(_apply(immersive));
  }

  /// Applies [immersive] for [owner] only while it is current. Without an
  /// owner the request is applied unconditionally.
  static Future<void> setImmersive(
    bool immersive, {
    ReaderSystemUiOwner? owner,
  }) async {
    if (owner != null && !identical(owner, _owner)) return;
    await _apply(immersive);
  }

  /// Restores the system bars unless another reader took ownership since.
  static Future<void> release(ReaderSystemUiOwner owner) async {
    if (!identical(owner, _owner)) return;
    _owner = null;
    await _apply(false);
  }

  static Future<void> _apply(bool immersive) async {
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          // WindowInsetsController is required on current Android SDK targets.
          final handled = await channel.invokeMethod<bool>(
            'setImmersive',
            immersive,
          );
          if (handled == true) return;
        } on MissingPluginException {
          // Fall back to the framework system UI mode below.
        }
      }
      await SystemChrome.setEnabledSystemUIMode(
        immersive ? SystemUiMode.manual : SystemUiMode.edgeToEdge,
        overlays: immersive
            ? const [SystemUiOverlay.top]
            : SystemUiOverlay.values,
      );
    } on PlatformException {
      // Application controls remain usable if the OS refuses system-bar changes.
    } on MissingPluginException {
      // Hosts without a system UI implementation keep their current bars.
    }
  }
}
