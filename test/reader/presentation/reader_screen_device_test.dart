import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/application/reader_providers.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/domain/reader_device_preferences.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_device_display.dart';
import 'package:inkora/reader/presentation/reader_screen.dart';
import 'package:inkora/reader/presentation/reader_system_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/reader_fakes.dart';
import '../../support/reader_widget_support.dart';

void main() {
  testWidgets(
    'the reader holds wake lock, orientation and brightness only while open',
    (tester) async {
      final window = <(String, Object?)>[];
      final orientations = <List<String>>[];
      ReaderDisplay.debugReset();
      tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(ReaderDisplay.channel, (call) async {
          window.add((call.method, call.arguments));
          return true;
        })
        ..setMockMethodCallHandler(ReaderSystemUi.channel, (_) async => true)
        ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemChrome.setPreferredOrientations') {
            orientations.add((call.arguments as List).cast<String>());
          }
          return null;
        });
      addTearDown(() {
        ReaderDisplay.debugReset();
        tester.binding.defaultBinaryMessenger
          ..setMockMethodCallHandler(ReaderDisplay.channel, null)
          ..setMockMethodCallHandler(ReaderSystemUi.channel, null)
          ..setMockMethodCallHandler(SystemChannels.platform, null);
      });
      final first = readerManifest(book: 'volume-1');
      final next = readerManifest(book: 'volume-2');
      final container = ProviderContainer(
        overrides: [
          for (final manifest in [first, next]) ...[
            openReaderProvider(manifest.bookId).overrideWith(
              (ref) async =>
                  OpenReader(manifest, FixturePageSource(), ReaderLocator(0)),
            ),
            readingSettingsProvider(manifest.bookId)
                .overrideWith((ref) => Stream.value(const ReadingSettings())),
          ],
          readerRepositoryProvider.overrideWith((ref) async => null),
        ],
      );
      addTearDown(container.dispose);
      const device = ReaderDevicePreferences(
        orientation: ReaderOrientation.portrait,
        brightness: .5,
      );
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navigator,
            home: const Scaffold(body: SizedBox.shrink()),
          ),
        ),
      );
      expect(window, isEmpty, reason: 'nothing changes outside the reader');
      unawaited(
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => ReaderScreen(bookId: first.bookId, device: device),
          ),
        ),
      );
      await settleReaderImages(tester);
      expect(window, contains(('setKeepScreenOn', true)));
      expect(window, contains(('setBrightness', .5)));
      expect(orientations.single, [
        'DeviceOrientation.portraitUp',
        'DeviceOrientation.portraitDown',
      ]);
      final applied = window.length;
      // The next volume replaces the route: nothing is released in between.
      unawaited(
        navigator.currentState!.pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => ReaderScreen(bookId: next.bookId, device: device),
          ),
        ),
      );
      await settleReaderImages(tester);
      expect(window, hasLength(applied));
      expect(orientations, hasLength(1));
      navigator.currentState!.pop();
      await settleReaderImages(tester);
      expect(window, contains(('setKeepScreenOn', false)));
      expect(window, contains(('setBrightness', null)));
      expect(orientations.last, isEmpty, reason: 'free rotation restored');
      expect(tester.takeException(), isNull);
    },
  );
}
