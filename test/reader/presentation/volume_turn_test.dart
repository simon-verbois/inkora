import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_viewport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/reader_fakes.dart';
import '../../support/reader_widget_support.dart';

void main() {
  for (final direction in ReadingDirection.values) {
    for (final doublePages in [false, true]) {
      testWidgets(
        'final swipe advances volume: $direction/double=$doublePages',
        (tester) async {
          tester.view.physicalSize = doublePages
              ? const Size(1024, 768)
              : const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final source = FixturePageSource();
          final navigation = ValueNotifier<ReaderLocator?>(null);
          addTearDown(navigation.dispose);
          final saved = <ReaderLocator>[];
          var ends = 0;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: ReaderViewport(
                  reader: OpenReader(
                    readerManifest(),
                    source,
                    ReaderLocator(0),
                  ),
                  settings: ReadingSettings(
                    direction: direction,
                    layout: doublePages
                        ? ReadingLayout.doublePage
                        : ReadingLayout.single,
                  ),
                  controlsVisible: false,
                  navigation: navigation,
                  onEnd: () => ends++,
                  saveLocator: (value) async => saved.add(value),
                ),
              ),
            ),
          );
          await settleReaderImages(tester);
          final view = find.byKey(const Key('paged-reader'));
          final forward = switch (direction) {
            ReadingDirection.leftToRight => Offset(
              -tester.view.physicalSize.width * .75,
              0,
            ),
            ReadingDirection.rightToLeft => Offset(
              tester.view.physicalSize.width * .75,
              0,
            ),
            ReadingDirection.vertical => Offset(
              0,
              -tester.view.physicalSize.height * .75,
            ),
          };
          final bounds = tester.getRect(view);
          Future<void> swipe(Offset movement) => tester.dragFrom(
            bounds.center - Offset(movement.dx.sign * bounds.width * .4, 0),
            movement,
          );
          // Entering the last page/spread alone must not leave the volume.
          navigation.value = ReaderLocator(doublePages ? 0 : 2);
          await settleReaderImages(tester);
          await swipe(forward);
          await settleReaderImages(tester);
          expect(saved.last.pageIndex, 3);
          expect(ends, 0);

          await swipe(forward * .05);
          await swipe(-forward);
          await settleReaderImages(tester);
          expect(ends, 0);
          navigation.value = ReaderLocator(3);
          await settleReaderImages(tester);
          final writesBeforeEnd = saved.length;
          final requests = source.requests.length;
          await swipe(forward);
          await settleReaderImages(tester);
          expect(ends, 1);
          expect(saved.length, writesBeforeEnd);
          expect(source.requests.length, requests);

          // Panning a zoomed final spread must never finish the book.
          final transform = tester
              .widgetList<InteractiveViewer>(find.byType(InteractiveViewer))
              .last
              .transformationController!;
          transform.value = Matrix4.diagonal3Values(2, 2, 1);
          await tester.pump();
          await swipe(forward);
          await settleReaderImages(tester);
          expect(ends, 1);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }

  for (final physics in [
    const ClampingScrollPhysics(),
    const BouncingScrollPhysics(),
  ]) {
    testWidgets('PageView terminal drag advances once with $physics', (
      tester,
    ) async {
      var ends = 0;
      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const MaterialScrollBehavior().copyWith(
            physics: physics,
          ),
          home: Scaffold(
            body: ReaderViewport(
              reader: OpenReader(
                readerManifest(count: 1),
                FixturePageSource(),
                ReaderLocator(0),
              ),
              settings: const ReadingSettings(layout: ReadingLayout.single),
              controlsVisible: false,
              onEnd: () => ends++,
              saveLocator: (_) async {},
            ),
          ),
        ),
      );
      await settleReaderImages(tester);
      // Exercise the scrollable's gesture path when it wins the arena over
      // InteractiveViewer, including a single-page volume.
      final position = tester
          .widget<PageView>(find.byKey(const Key('paged-reader')))
          .controller!
          .position;
      final drag = position.drag(DragStartDetails(), () {});
      for (var i = 0; i < 6; i++) {
        drag.update(
          DragUpdateDetails(
            globalPosition: Offset.zero,
            delta: const Offset(-30, 0),
            primaryDelta: -30,
          ),
        );
        await tester.pump();
      }
      expect(ends, 0, reason: 'Handoff waits for gesture release');
      drag.end(DragEndDetails(primaryVelocity: 0));
      await settleReaderImages(tester);
      expect(ends, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final direction in ReadingDirection.values) {
    testWidgets('first-page swipe back leaves the volume: $direction', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var starts = 0, ends = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReaderViewport(
              reader: OpenReader(
                readerManifest(),
                FixturePageSource(),
                ReaderLocator(0),
              ),
              settings: ReadingSettings(
                direction: direction,
                layout: ReadingLayout.single,
              ),
              controlsVisible: false,
              onStart: () => starts++,
              onEnd: () => ends++,
              saveLocator: (_) async {},
            ),
          ),
        ),
      );
      await settleReaderImages(tester);
      final bounds = tester.getRect(find.byKey(const Key('paged-reader')));
      final forward = switch (direction) {
        ReadingDirection.leftToRight => Offset(-bounds.width * .75, 0),
        ReadingDirection.rightToLeft => Offset(bounds.width * .75, 0),
        ReadingDirection.vertical => Offset(0, -bounds.height * .75),
      };
      Future<void> swipe(Offset movement) => tester.dragFrom(
        bounds.center - Offset(movement.dx.sign * bounds.width * .4, 0),
        movement,
      );
      // Moving into the book is not a handoff; pulling back on page one is.
      await swipe(forward);
      await settleReaderImages(tester);
      expect((starts, ends), (0, 0));
      await swipe(-forward);
      await settleReaderImages(tester);
      expect((starts, ends), (0, 0), reason: 'landing on page one is silent');
      await swipe(-forward);
      await settleReaderImages(tester);
      expect((starts, ends), (1, 0));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final physics in [
    const ClampingScrollPhysics(),
    const BouncingScrollPhysics(),
  ]) {
    for (final atEnd in [false, true]) {
      testWidgets('webtoon ${atEnd ? 'bottom' : 'top'} pull hands off once '
          'with $physics', (tester) async {
        var starts = 0, ends = 0;
        await tester.pumpWidget(
          MaterialApp(
            scrollBehavior: const MaterialScrollBehavior().copyWith(
              physics: physics,
            ),
            home: Scaffold(
              body: ReaderViewport(
                reader: OpenReader(
                  readerManifest(),
                  FixturePageSource(),
                  ReaderLocator(0),
                ),
                settings: const ReadingSettings(mode: ReadingMode.webtoon),
                controlsVisible: false,
                onStart: () => starts++,
                onEnd: () => ends++,
                saveLocator: (_) async {},
              ),
            ),
          ),
        );
        await settleReaderImages(tester);
        final position = tester
            .widget<ListView>(find.byKey(const Key('webtoon-reader')))
            .controller!
            .position;
        Future<void> pull(double sign) async {
          final drag = position.drag(DragStartDetails(), () {});
          for (var i = 0; i < 6; i++) {
            drag.update(
              DragUpdateDetails(
                globalPosition: Offset.zero,
                delta: Offset(0, 30 * sign),
                primaryDelta: 30 * sign,
              ),
            );
            await tester.pump();
          }
          expect((starts, ends), (0, 0), reason: 'waits for release');
          drag.end(DragEndDetails(primaryVelocity: 0));
          await settleReaderImages(tester);
        }

        // Scrolling through the middle never leaves the volume.
        position.jumpTo(position.maxScrollExtent / 2);
        await tester.pump();
        await pull(-1);
        await pull(1);
        expect((starts, ends), (0, 0));
        position.jumpTo(atEnd ? position.maxScrollExtent : 0);
        await tester.pump();
        await pull(atEnd ? -1 : 1);
        expect((starts, ends), atEnd ? (0, 1) : (1, 0));
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
