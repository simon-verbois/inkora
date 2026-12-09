import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/reader_device_preferences.dart';

/// Opaque claim on the reader's window state (screen wake lock, orientation
/// lock, brightness). Only the current owner may change or restore it, so a
/// replaced reader cannot undo its successor, exactly like `ReaderSystemUi`.
final class ReaderDisplayOwner {
  ReaderDisplayOwner._();
}

/// Applies [ReaderDevicePreferences] for as long as a reader is open and
/// restores the app defaults (system timeout, free rotation, system
/// brightness) when the last reader closes.
///
/// Every call happens at reader entry, exit or when a preference changes; the
/// class is never touched per frame or per page turn. Android uses the
/// `inkora/reader_display` channel (window flag and window brightness only,
/// no permission, never the system brightness setting) and Flutter's own
/// `SystemChrome` for orientation. Other hosts keep their current state.
abstract final class ReaderDisplay {
  static const channel = MethodChannel('inkora/reader_display');

  static ReaderDisplayOwner? _owner;

  /// What is currently applied, so unchanged preferences cost nothing.
  static ReaderDevicePreferences? _applied;

  /// Starts a reader's ownership. Route replacement mounts the next reader
  /// before the previous one is disposed; the newest owner wins.
  static ReaderDisplayOwner acquire(ReaderDevicePreferences preferences) {
    final owner = ReaderDisplayOwner._();
    reacquire(owner, preferences);
    return owner;
  }

  /// Makes [owner] current again and applies [preferences].
  static void reacquire(
    ReaderDisplayOwner owner,
    ReaderDevicePreferences preferences,
  ) {
    _owner = owner;
    unawaited(_apply(preferences));
  }

  /// Applies changed [preferences] for [owner] only while it is current.
  static Future<void> update(
    ReaderDisplayOwner owner,
    ReaderDevicePreferences preferences,
  ) async {
    if (!identical(owner, _owner)) return;
    await _apply(preferences);
  }

  /// Restores the defaults unless another reader took ownership since.
  static Future<void> release(ReaderDisplayOwner owner) async {
    if (!identical(owner, _owner)) return;
    _owner = null;
    await _apply(const ReaderDevicePreferences(keepScreenOn: false));
  }

  static List<DeviceOrientation> orientationsFor(ReaderOrientation value) =>
      switch (value) {
        ReaderOrientation.auto => const [],
        ReaderOrientation.portrait => const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ],
        ReaderOrientation.landscape => const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ],
      };

  static Future<void> _apply(ReaderDevicePreferences next) async {
    final before = _applied;
    _applied = next;
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final mobile =
        android || (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);
    if (!mobile) return;
    try {
      if (before?.orientation != next.orientation &&
          (before != null || next.orientation != ReaderOrientation.auto)) {
        await SystemChrome.setPreferredOrientations(
          orientationsFor(next.orientation),
        );
      }
      if (!android) return;
      if (before?.keepScreenOn != next.keepScreenOn &&
          (before != null || next.keepScreenOn)) {
        await channel.invokeMethod<bool>('setKeepScreenOn', next.keepScreenOn);
      }
      if (before?.brightness != next.brightness &&
          (before != null || next.brightness != null)) {
        await channel.invokeMethod<bool>('setBrightness', next.brightness);
      }
    } on PlatformException {
      // The reader stays usable if the OS refuses a window change.
    } on MissingPluginException {
      // Hosts without the native adapter keep their current window state.
    }
  }

  /// Test hook: forget ownership and the applied snapshot.
  @visibleForTesting
  static void debugReset() {
    _owner = null;
    _applied = null;
  }
}
