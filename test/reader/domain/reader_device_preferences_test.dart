import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/reader/domain/reader_device_preferences.dart';
import 'package:inkora/reader/domain/reading_settings.dart';

void main() {
  group('ReaderDevicePreferences', () {
    test('defaults keep today\'s behavior except the reader wake lock', () {
      const defaults = ReaderDevicePreferences();
      expect(defaults.keepScreenOn, isTrue);
      expect(defaults.orientation, ReaderOrientation.auto);
      expect(defaults.brightness, isNull);
      expect(defaults.edgeTap, ReaderEdgeTap.controls);
      expect(defaults.reverseEdgeTaps, isFalse);
      expect(defaults.doubleTapZoom, isFalse);
      expect(ReaderDevicePreferences.fromJson(null), defaults);
      expect(ReaderDevicePreferences.fromJson('x'), defaults);
      expect(ReaderDevicePreferences.fromJson(<String, Object?>{}), defaults);
    });

    test('round-trips and rejects malformed fields one by one', () {
      const custom = ReaderDevicePreferences(
        keepScreenOn: false,
        orientation: ReaderOrientation.landscape,
        brightness: .35,
        edgeTap: ReaderEdgeTap.turnPage,
        reverseEdgeTaps: true,
        doubleTapZoom: true,
      );
      expect(ReaderDevicePreferences.fromJson(custom.toJson()), custom);
      final partial = ReaderDevicePreferences.fromJson({
        'keepScreenOn': 'no',
        'orientation': 'diagonal',
        'brightness': 7,
        'edgeTap': 'turnPage',
        'reverseEdgeTaps': 1,
        'doubleTapZoom': true,
      });
      expect(partial.keepScreenOn, isTrue);
      expect(partial.orientation, ReaderOrientation.auto);
      expect(partial.brightness, isNull);
      expect(partial.edgeTap, ReaderEdgeTap.turnPage);
      expect(partial.reverseEdgeTaps, isFalse);
      expect(partial.doubleTapZoom, isTrue);
      for (final bad in [0, .01, double.nan, double.infinity, 1.5, '.5']) {
        expect(
          ReaderDevicePreferences.fromJson({'brightness': bad}).brightness,
          isNull,
        );
      }
      expect(
        ReaderDevicePreferences.fromJson({'brightness': .05}).brightness,
        .05,
      );
    });

    test('copyWith can return to the system brightness', () {
      const custom = ReaderDevicePreferences(brightness: .4);
      expect(
        custom.copyWith(orientation: ReaderOrientation.portrait).brightness,
        .4,
      );
      expect(custom.copyWith(systemBrightness: true).brightness, isNull);
    });

    test(
      'UiPreferences persists device settings and stays backward compatible',
      () {
        expect(const UiPreferences().reader, const ReaderDevicePreferences());
        expect(const UiPreferences().highContrast, isFalse);
        expect(const UiPreferences().largeTouchTargets, isFalse);
        // Payloads written before these settings existed.
        final legacy = UiPreferences.fromJson({'appearance': 'dark'});
        expect(legacy.reader, const ReaderDevicePreferences());
        expect(legacy.highContrast, isFalse);
        expect(legacy.largeTouchTargets, isFalse);
        const custom = UiPreferences(
          reader: ReaderDevicePreferences(
            orientation: ReaderOrientation.portrait,
            doubleTapZoom: true,
          ),
          highContrast: true,
          largeTouchTargets: true,
        );
        final restored = UiPreferences.fromJson(custom.toJson());
        expect(restored.reader, custom.reader);
        expect(restored.highContrast, isTrue);
        expect(restored.largeTouchTargets, isTrue);
        expect(
          UiPreferences.fromJson({'reader': 'bad', 'highContrast': 'yes'})
              .reader,
          const ReaderDevicePreferences(),
        );
        expect(UiPreferences.setupVersion, 6);
      },
    );
  });

  group('readerTapResult', () {
    const size = Size(1000, 2000);
    ReaderTapResult tap(
      double x,
      double y, {
      ReaderEdgeTap edgeTap = ReaderEdgeTap.turnPage,
      ReadingDirection direction = ReadingDirection.leftToRight,
      bool reverse = false,
      bool zoomed = false,
    }) => readerTapResult(
      position: Offset(x, y),
      size: size,
      edgeTap: edgeTap,
      direction: direction,
      reverse: reverse,
      zoomed: zoomed,
    );

    test('the default mode always toggles the controls', () {
      for (final x in [0.0, 100.0, 500.0, 900.0, 1000.0]) {
        expect(
          tap(x, 100, edgeTap: ReaderEdgeTap.controls),
          ReaderTapResult.toggleControls,
        );
      }
    });

    test(
      'left-to-right: left goes back, right goes forward, centre toggles',
      () {
        expect(tap(50, 900), ReaderTapResult.previous);
        expect(tap(299, 900), ReaderTapResult.previous);
        expect(tap(500, 900), ReaderTapResult.toggleControls);
        expect(tap(701, 900), ReaderTapResult.next);
        expect(tap(980, 900), ReaderTapResult.next);
      },
    );

    test('right-to-left advances on the left edge', () {
      const rtl = ReadingDirection.rightToLeft;
      expect(tap(50, 900, direction: rtl), ReaderTapResult.next);
      expect(tap(950, 900, direction: rtl), ReaderTapResult.previous);
      expect(tap(500, 900, direction: rtl), ReaderTapResult.toggleControls);
    });

    test('reverse swaps the edges in every direction', () {
      expect(tap(50, 900, reverse: true), ReaderTapResult.next);
      expect(tap(950, 900, reverse: true), ReaderTapResult.previous);
      const rtl = ReadingDirection.rightToLeft;
      expect(
        tap(50, 900, direction: rtl, reverse: true),
        ReaderTapResult.previous,
      );
      expect(tap(500, 900, reverse: true), ReaderTapResult.toggleControls);
    });

    test('vertical readers use the top and bottom bands', () {
      const vertical = ReadingDirection.vertical;
      expect(tap(500, 100, direction: vertical), ReaderTapResult.previous);
      expect(
        tap(500, 1000, direction: vertical),
        ReaderTapResult.toggleControls,
      );
      expect(tap(500, 1900, direction: vertical), ReaderTapResult.next);
      // The side edges do nothing special when reading vertically.
      expect(
        tap(10, 1000, direction: vertical),
        ReaderTapResult.toggleControls,
      );
      expect(
        tap(500, 100, direction: vertical, reverse: true),
        ReaderTapResult.next,
      );
    });

    test('a zoomed page or an empty surface falls back to the controls', () {
      expect(tap(50, 900, zoomed: true), ReaderTapResult.toggleControls);
      expect(
        readerTapResult(
          position: const Offset(10, 10),
          size: Size.zero,
          edgeTap: ReaderEdgeTap.turnPage,
          direction: ReadingDirection.leftToRight,
        ),
        ReaderTapResult.toggleControls,
      );
      expect(
        readerTapResult(
          position: const Offset(double.nan, 10),
          size: size,
          edgeTap: ReaderEdgeTap.turnPage,
          direction: ReadingDirection.leftToRight,
        ),
        ReaderTapResult.toggleControls,
      );
    });
  });
}
