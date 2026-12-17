import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/widgets/ink_surface.dart';
import 'package:inkora/reader/application/reader_providers.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_chrome.dart';
import 'package:inkora/reader/presentation/reader_page_image.dart';
import 'package:inkora/reader/presentation/reader_screen.dart';
import 'package:inkora/reader/presentation/reader_system_ui.dart';
import 'package:inkora/reader/presentation/reader_viewport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/reader_fakes.dart';
import '../../support/reader_widget_support.dart';

void main() {
  testWidgets(
    'replacing a reader route keeps the successor immersive (next volume)',
    (tester) async {
      final calls = <bool>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        ReaderSystemUi.channel,
        (call) async {
          calls.add(call.arguments as bool);
          return true;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          ReaderSystemUi.channel,
          null,
        ),
      );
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
      unawaited(
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => ReaderScreen(bookId: first.bookId),
          ),
        ),
      );
      await settleReaderImages(tester);
      expect(calls, [true]);
      unawaited(
        // "Read next volume" and auto-continue replace the reader route: the
        // successor mounts before the replaced reader is disposed.
        navigator.currentState!.pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => ReaderScreen(bookId: next.bookId),
          ),
        ),
      );
      await settleReaderImages(tester);
      expect(find.byType(ReaderScreen), findsOneWidget);
      expect(calls, [true, true]);
      expect(calls.last, isTrue);
      navigator.currentState!.pop();
      await settleReaderImages(tester);
      expect(find.byType(ReaderScreen), findsNothing);
      expect(calls, [true, true, false]);
      expect(tester.takeException(), isNull);
    },
  );

  for (final mode in ReadingMode.values) {
    for (final size in [const Size(390, 844), const Size(1024, 768)]) {
      testWidgets(
        '$mode reader tap toggles fullscreen overlays without moving pages at $size',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.view.padding = const FakeViewPadding(top: 24);
          addTearDown(tester.view.resetPadding);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final calls = <bool>[];
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            ReaderSystemUi.channel,
            (call) async {
              calls.add(call.arguments as bool);
              return true;
            },
          );
          addTearDown(
            () => tester.binding.defaultBinaryMessenger
                .setMockMethodCallHandler(ReaderSystemUi.channel, null),
          );
          final manifest = readerManifest(count: 10);
          final container = ProviderContainer(
            overrides: [
              openReaderProvider(manifest.bookId).overrideWith(
                (ref) async => OpenReader(
                  manifest,
                  FixturePageSource(),
                  ReaderLocator(1, .2),
                ),
              ),
              readingSettingsProvider(manifest.bookId).overrideWith(
                (ref) => Stream.value(
                  ReadingSettings(mode: mode, spreadOffset: false),
                ),
              ),
              readerRepositoryProvider.overrideWith((ref) async => null),
            ],
          );
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(home: ReaderScreen(bookId: manifest.bookId)),
            ),
          );
          await settleReaderImages(tester);
          final viewport = find.byType(ReaderViewport);
          final originalState = tester.state(viewport);
          final rect = tester.getRect(viewport);
          double position() => mode == ReadingMode.webtoon
              ? tester
                    .widget<ListView>(find.byKey(const Key('webtoon-reader')))
                    .controller!
                    .offset
              : tester
                    .widget<PageView>(find.byKey(const Key('paged-reader')))
                    .controller!
                    .page!;
          final initial = position();
          if (mode == ReadingMode.webtoon) {
            final list = tester.widget<ListView>(
              find.byKey(const Key('webtoon-reader')),
            );
            final imageWidth = tester
                .getSize(find.byType(ReaderPageImage).first)
                .width;
            expect(
              imageWidth,
              closeTo(
                size.width <= size.height ? size.width : size.height * .85,
                .01,
              ),
            );
            for (final x in [1.0, 32.0, size.width - 32, size.width - 1]) {
              final before = position();
              await tester.dragFrom(
                Offset(x, size.height / 2),
                const Offset(0, -180),
              );
              await settleReaderImages(tester);
              expect(
                position(),
                greaterThan(before),
                reason: 'vertical drag at x=$x',
              );
              expect(find.byType(ReaderTopBar), findsNothing);
            }
            list.controller!.jumpTo(initial);
            await settleReaderImages(tester);
          }

          expect(find.byType(ReaderTopBar), findsNothing);
          expect(find.byKey(const Key('reader-page-slider')), findsNothing);
          expect(calls, [true]);
          // An edge tap reveals controls instead of changing the page.
          await tester.tapAt(Offset(20, size.height / 2));
          await settleReaderImages(tester);
          expect(find.byType(ReaderTopBar), findsOneWidget);
          final topSurface = find.descendant(
            of: find.byType(ReaderTopBar),
            matching: find.byType(InkOverlaySurface),
          );
          expect(tester.getTopLeft(topSurface).dy, 32);

          final doublePages =
              mode != ReadingMode.webtoon &&
              ReadingSettings(
                mode: mode,
                spreadOffset: false,
              ).useDoublePages(size.width, size.height);
          expect(
            find.textContaining(doublePages ? 'Page 1–2/' : 'Page 2/'),
            findsOneWidget,
          );
          expect(tester.getRect(viewport), rect);
          expect(tester.state(viewport), same(originalState));
          expect(position(), closeTo(initial, .01));
          expect(calls, [true]);
          // Controls have their own tap handlers and do not toggle the overlay.
          await tester.tap(find.byTooltip('Next page'));
          await settleReaderImages(tester);
          expect(
            find.textContaining(doublePages ? 'Page 3–4/' : 'Page 3/'),
            findsOneWidget,
          );
          expect(calls, [true]);
          final advanced = position();
          TransformationController? transform;
          if (mode != ReadingMode.webtoon) {
            transform = tester
                .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
                .transformationController!;
            transform.value = Matrix4.diagonal3Values(2, 2, 1);
            await tester.pump();
          }
          expect(find.text('Invalid image — retry page'), findsNothing);
          await tester.tapAt(tester.getCenter(viewport));
          await settleReaderImages(tester);
          expect(find.byType(ReaderTopBar), findsNothing);
          expect(find.byKey(const Key('reader-position')), findsNothing);
          expect(position(), closeTo(advanced, .01));
          expect(calls, [true]);
          if (transform != null) {
            expect(transform.value.getMaxScaleOnAxis(), 2);
            transform.value = Matrix4.identity();
            await tester.pump();
          }
          if (mode == ReadingMode.webtoon) {
            await tester.drag(
              find.byKey(const Key('webtoon-reader')),
              const Offset(0, -500),
            );
          } else {
            final bounds = tester.getRect(
              find.byKey(const Key('paged-reader')),
            );
            final direction = mode == ReadingMode.manga ? 1 : -1;
            await tester.dragFrom(
              bounds.center - Offset(direction * bounds.width * .4, 0),
              Offset(direction * bounds.width * .8, 0),
            );
          }
          await settleReaderImages(tester);
          expect(find.byType(ReaderTopBar), findsNothing);
          expect(position(), greaterThan(advanced));
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await settleReaderImages(tester);
          expect(find.byType(ReaderTopBar), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await settleReaderImages(tester);
          expect(find.byType(ReaderTopBar), findsNothing);
          await tester.pumpWidget(const SizedBox.shrink());
          await settleReaderImages(tester);
          expect(calls, [true, false]);
          container.dispose();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
