import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/icons/inkora_icons.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_page_curl.dart';
import 'package:inkora/reader/presentation/reader_page_image.dart';
import 'package:inkora/reader/presentation/reader_viewport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/reader_fakes.dart';
import '../../support/reader_widget_support.dart';

void main() {
  for (final (animation, reduced) in [
    (true, false),
    (false, false),
    (true, true),
  ]) {
    testWidgets(
      'page controls honor animation $animation and reduced motion $reduced',
      (tester) async {
        final reader = OpenReader(
          readerManifest(),
          FixturePageSource(),
          ReaderLocator(0),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Scaffold(
                body: ReaderViewport(
                  reader: reader,
                  settings: ReadingSettings(
                    layout: ReadingLayout.single,
                    pageAnimation: animation,
                  ),
                  saveLocator: (_) async {},
                ),
              ),
            ),
          ),
        );
        await settleReaderImages(tester);
        await tester.tap(find.byTooltip('Next page'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final controller = tester
            .widget<PageView>(find.byKey(const Key('paged-reader')))
            .controller!;
        if (animation && !reduced) {
          expect(controller.page, 0);
          expect(await curlOverlayAlpha(tester), 255);
        } else {
          expect(controller.page, 1);
          expect(await curlOverlayAlpha(tester), 0);
        }
        await settleReaderImages(tester);
        expect(controller.page, 1);
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final (size, direction, layout, sign, next) in [
    (
      const Size(390, 844),
      ReadingDirection.leftToRight,
      ReadingLayout.single,
      -1.0,
      1,
    ),
    (
      const Size(1024, 768),
      ReadingDirection.rightToLeft,
      ReadingLayout.doublePage,
      1.0,
      3,
    ),
  ]) {
    testWidgets('curl tracks, cancels and commits a $direction drag at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final source = FixturePageSource();
      final saved = <ReaderLocator>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReaderViewport(
              controlsVisible: false,
              reader: OpenReader(
                readerManifest(count: 6),
                source,
                ReaderLocator(0),
              ),
              settings: ReadingSettings(layout: layout, direction: direction),
              saveLocator: (locator) async => saved.add(locator),
            ),
          ),
        ),
      );
      await settleReaderImages(tester);
      final pages = find.byKey(const Key('paged-reader'));
      final pageView = tester.widget<PageView>(pages);
      final rect = tester.getRect(pages);
      final origin = Offset(
        rect.center.dx - sign * rect.width * .35,
        rect.top + rect.height * .3,
      );
      final centerDrag = await tester.startGesture(rect.center);
      await centerDrag.moveBy(Offset(sign * rect.width * .44, 0));
      await tester.pump();
      expect(pageView.controller!.page, 0);
      expect(await curlOverlayAlpha(tester), 0);
      await centerDrag.up();
      await settleReaderImages(tester);
      expect(pageView.controller!.page, 0);
      expect(saved, isEmpty);
      for (final outcome in [
        'short',
        'diagonal return',
        'partial',
        'slow',
        'held',
        'rewind',
        'reverse fling',
        'pinch',
        'cancel',
        'commit',
        'fling',
      ]) {
        final dragPageView = tester.widget<PageView>(pages);
        final requests = [...source.requests];
        final gesture = await tester.startGesture(origin);
        final distance =
            rect.width *
            switch (outcome) {
              'short' => .12,
              'diagonal return' => .20,
              'partial' => .47,
              'slow' || 'held' || 'fling' => .30,
              'reverse fling' => .57,
              'pinch' || 'commit' => .55,
              _ => .80,
            };
        final steps = outcome == 'slow' ? 16 : 4;
        final stepTime = Duration(milliseconds: outcome == 'slow' ? 32 : 12);
        final diagonal = outcome == 'fling' || outcome == 'diagonal return';
        final vertical = diagonal ? -sign * distance * .16 : 0.0;
        for (var i = 1; i <= steps; i++) {
          await gesture.moveBy(
            Offset(sign * distance / steps, vertical / steps),
            timeStamp: stepTime * i,
          );
          await tester.pump(stepTime);
        }
        expect(pageView.controller!.page, 0);
        expect(tester.widget(pages), same(dragPageView), reason: outcome);
        expect(source.requests, requests);
        expect(saved, isEmpty);
        expect(await curlOverlayAlpha(tester), 255);
        if (outcome == 'reverse fling') {
          for (var i = 1; i <= 3; i++) {
            await gesture.moveBy(
              Offset(-sign * rect.width * .01, 0),
              timeStamp: Duration(milliseconds: 48 + i * 8),
            );
            await tester.pump(const Duration(milliseconds: 8));
          }
          await gesture.up(timeStamp: const Duration(milliseconds: 73));
        } else if (outcome == 'rewind') {
          await gesture.moveBy(Offset(-sign * rect.width * .30, 15));
          await gesture.up();
        } else if (outcome == 'pinch') {
          final secondFinger = await tester.startGesture(rect.center);
          await gesture.up();
          await secondFinger.up();
        } else if (outcome == 'cancel') {
          await gesture.cancel();
        } else {
          final pause = switch (outcome) {
            'fling' || 'slow' || 'short' || 'diagonal return' => Duration.zero,
            _ => const Duration(milliseconds: 120),
          };
          await tester.pump(pause);
          await gesture.up(
            timeStamp:
                stepTime * steps + pause + const Duration(milliseconds: 1),
          );
        }
        final committed = outcome == 'commit' || outcome == 'fling';
        await tester.pump();
        if (diagonal) {
          await tester.pump(const Duration(milliseconds: 12));
          final painter =
              tester
                      .widget<CustomPaint>(
                        find.byKey(const Key('reader-page-curl')),
                      )
                      .painter!
                  as ReaderPageCurlPainter;
          final curl = painter.current()!;
          final progress = painter.motion.value;
          final settled = curl.fold(
            progress,
            elapsed: painter.motion.lastElapsedDuration!,
          );
          final atRelease = curl.fold(progress);
          // The normal points opposite to the pulled corner.
          expect(
            (settled.normal.dy - atRelease.normal.dy) * sign,
            greaterThan(0),
          );
        }
        await tester.pump(Duration(milliseconds: diagonal ? 48 : 60));
        expect(pageView.controller!.page, 0);
        expect(saved, isEmpty);
        if (outcome == 'commit') {
          final nextGesture = await tester.startGesture(origin);
          await nextGesture.moveBy(Offset(sign * rect.width * .12, 0));
          await nextGesture.cancel();
        }
        await settleReaderImages(tester);
        expect(await curlOverlayAlpha(tester), 0);
        expect(pageView.controller!.page, committed ? 1 : 0, reason: outcome);
        expect(
          saved.map((locator) => locator.pageIndex),
          committed ? [next] : isEmpty,
        );
        if (outcome == 'commit') {
          pageView.controller!.jumpToPage(0);
          await settleReaderImages(tester);
          saved.clear();
        }
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets(
    'scrubbing retains the page subtree and commits once on release',
    (tester) async {
      final source = FixturePageSource();
      final saved = <ReaderLocator>[];
      final manifest = readerManifest(count: 10);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReaderViewport(
              reader: OpenReader(manifest, source, ReaderLocator(0)),
              settings: const ReadingSettings(layout: ReadingLayout.single),
              saveLocator: (locator) async => saved.add(locator),
            ),
          ),
        ),
      );
      await settleReaderImages(tester);
      final pages = find.byKey(const Key('paged-reader'));
      final subtree = tester.widget(pages);
      final requests = source.requests.length;
      final slider = find.byKey(const Key('reader-page-slider'));
      final bounds = tester.getRect(slider);
      final gesture = await tester.startGesture(
        Offset(bounds.left + 30, bounds.center.dy),
      );
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(12, 0));
        await tester.pump();
        expect(tester.widget(pages), same(subtree));
        expect(source.requests, hasLength(requests));
        expect(saved, isEmpty);
      }
      await gesture.up();
      await settleReaderImages(tester);
      expect(saved, hasLength(1));
      expect(saved.single.pageIndex, greaterThan(0));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  Future<void> mount(
    WidgetTester tester,
    OpenReader opened,
    ReadingSettings settings,
    List<ReaderLocator> saved,
  ) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ReaderViewport(
          key: ValueKey(opened.manifest.key(0)),
          reader: opened,
          settings: settings,
          saveLocator: (locator) async => saved.add(locator),
        ),
      ),
    ),
  );

  testWidgets(
    'live preference changes keep the viewport, acquisitions and decoded image identities',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final source = FixturePageSource();
      final reader = OpenReader(
        readerManifest(count: 8),
        source,
        ReaderLocator(2),
      );
      List<ImageProvider> providers() => tester
          .widgetList<Image>(find.byType(Image, skipOffstage: false))
          .map((image) => image.image)
          .toList();
      const base = ReadingSettings(layout: ReadingLayout.single);
      await mount(tester, reader, base, []);
      await settleReaderImages(tester);
      final state = tester.state(find.byType(ReaderViewport));
      final requests = source.requests.length;
      final before = providers();
      expect(before, isNotEmpty);
      // Paint-only changes (background, page animation, image filter) reuse
      // the mounted viewport, encoded bytes and decoded identities.
      for (final settings in [
        const ReadingSettings(
          layout: ReadingLayout.single,
          background: ReadingBackground.sepia,
        ),
        const ReadingSettings(
          layout: ReadingLayout.single,
          background: ReadingBackground.sepia,
          pageAnimation: false,
          imageQuality: {
            RasterFormat.jpeg: RasterQuality(filter: VisualFilter.grayscale),
          },
        ),
      ]) {
        await mount(tester, reader, settings, []);
        await settleReaderImages(tester);
        expect(tester.state(find.byType(ReaderViewport)), same(state));
        expect(source.requests.length, requests);
        expect(providers(), before);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'rotation refits the viewport and clears the previous zoom without moving pages',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(768, 1024);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final reader = OpenReader(
        readerManifest(),
        FixturePageSource(),
        ReaderLocator(0),
      );
      final saved = <ReaderLocator>[];
      await mount(
        tester,
        reader,
        const ReadingSettings(layout: ReadingLayout.single),
        saved,
      );
      await settleReaderImages(tester);
      final controller = tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
          .transformationController!;
      controller.value = Matrix4.diagonal3Values(2, 2, 1);
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), 2);
      tester.view.physicalSize = const Size(1024, 768);
      await settleReaderImages(tester);
      expect(controller.value.getMaxScaleOnAxis(), 1);
      expect(find.textContaining('Page 1/'), findsOneWidget);
      expect(find.byKey(const ValueKey('page-image-0')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final direction in ReadingDirection.values) {
    testWidgets(
      'paged reader restores and navigates first/last pages in ${direction.name}',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final manifest = readerManifest(count: 3);
        final remote = FixturePageSource();
        final saved = <ReaderLocator>[];
        final reader = OpenReader(manifest, remote, ReaderLocator(1));
        await mount(
          tester,
          reader,
          ReadingSettings(direction: direction),
          saved,
        );
        await settleReaderImages(tester);
        expect(find.textContaining('Page 2/'), findsOneWidget);
        expect(find.byKey(const ValueKey('page-image-1')), findsOneWidget);
        await tester.tap(find.byTooltip('Next page'));
        await settleReaderImages(tester);
        expect(find.textContaining('Page 3/'), findsOneWidget);
        expect(
          tester
              .widget<IconButton>(
                find.widgetWithIcon(IconButton, InkIcons.caretRight),
              )
              .onPressed,
          isNull,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.home);
        await settleReaderImages(tester);
        expect(find.textContaining('Page 1/'), findsOneWidget);
        expect(
          tester
              .widget<IconButton>(
                find.widgetWithIcon(IconButton, InkIcons.caretLeft),
              )
              .onPressed,
          isNull,
        );
        expect(saved.map((p) => p.pageIndex), containsAll([2, 0]));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  testWidgets('RTL swipes preserve logical order and zoom disables paging', (
    tester,
  ) async {
    final reader = OpenReader(
      readerManifest(),
      FixturePageSource(),
      ReaderLocator(0),
    );
    await mount(
      tester,
      reader,
      const ReadingSettings(
        direction: ReadingDirection.rightToLeft,
        layout: ReadingLayout.single,
      ),
      [],
    );
    await settleReaderImages(tester);
    final bounds = tester.getRect(find.byKey(const Key('paged-reader')));
    await tester.dragFrom(
      Offset(bounds.left + bounds.width * .1, bounds.center.dy),
      Offset(bounds.width * .75, 0),
    );
    await settleReaderImages(tester);
    expect(find.textContaining('Page 2/'), findsOneWidget);
    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer).first,
    );
    viewer.transformationController!.value = Matrix4.diagonal3Values(2, 2, 1);
    await tester.pump();
    expect(
      tester.widget<PageView>(find.byKey(const Key('paged-reader'))).physics,
      isA<NeverScrollableScrollPhysics>(),
    );
    viewer.transformationController!.value = Matrix4.identity();
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'landscape tablet spreads show stable page indexes and preserve page when returning to portrait',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 768);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final reader = OpenReader(
        readerManifest(),
        FixturePageSource(),
        ReaderLocator(2),
      );
      await mount(tester, reader, const ReadingSettings(spreads: true), []);
      await settleReaderImages(tester);
      expect(find.byKey(const ValueKey('page-image-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('page-image-3')), findsOneWidget);
      // Tablet portrait keeps the automatic spread; a phone-sized portrait
      // window returns to single pages at the same position.
      tester.view.physicalSize = const Size(768, 1024);
      await settleReaderImages(tester);
      expect(find.textContaining('Page 3–4/'), findsOneWidget);
      tester.view.physicalSize = const Size(390, 844);
      await settleReaderImages(tester);
      expect(find.textContaining('Page 3/'), findsOneWidget);
      expect(find.byKey(const ValueKey('page-image-2')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'webtoon uses viewport-relative lazy demand and restores normalized position through resize and mode changes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final manifest = readerManifest(count: 100);
      final source = FixturePageSource();
      final saved = <ReaderLocator>[];
      final reader = OpenReader(manifest, source, ReaderLocator(40, .35));
      await mount(
        tester,
        reader,
        const ReadingSettings(mode: ReadingMode.webtoon),
        saved,
      );
      await settleReaderImages(tester);
      expect(find.textContaining('Page 41/'), findsOneWidget);
      expect(source.requests.length, lessThanOrEqualTo(12));
      expect(
        source.requests.every((k) => k.pageIndex >= 36 && k.pageIndex <= 46),
        isTrue,
      );
      await tester.drag(
        find.byKey(const Key('webtoon-reader')),
        const Offset(0, -250),
      );
      await settleReaderImages(tester);
      await tester.pump(const Duration(milliseconds: 200));
      final before = saved.last;
      tester.view.physicalSize = const Size(768, 1024);
      await settleReaderImages(tester);
      await tester.pump(const Duration(milliseconds: 200));
      final after = saved.last;
      expect(after.pageIndex, before.pageIndex);
      expect(after.fraction, closeTo(before.fraction, .005));
      await mount(tester, reader, const ReadingSettings(), saved);
      await settleReaderImages(tester);
      // Tablet portrait pairs comics pages; the spread contains the page.
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.key == const Key('reader-position') &&
              RegExp('Page (\\d+)(–(\\d+))?').hasMatch(widget.data ?? '') &&
              () {
                final match = RegExp('Page (\\d+)(–(\\d+))?')
                    .firstMatch(widget.data!)!;
                final first = int.parse(match[1]!);
                final last = int.parse(match[3] ?? match[1]!);
                return first <= after.pageIndex + 1 &&
                    after.pageIndex + 1 <= last;
              }(),
        ),
        findsOneWidget,
      );
      await mount(
        tester,
        reader,
        const ReadingSettings(mode: ReadingMode.webtoon),
        saved,
      );
      await settleReaderImages(tester);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'leaving a pending page cancels fetch and offline page errors can retry',
    (tester) async {
      final source = FixturePageSource()..hold = true;
      final manifest = readerManifest(count: 1);
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 300,
            height: 500,
            child: ReaderPageImage(
              manifest: manifest,
              index: 0,
              source: source,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(source.cancelled, [manifest.key(0)]);
      source.hold = false;
      source.offline = true;
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 300,
            height: 500,
            child: ReaderPageImage(
              manifest: manifest,
              index: 0,
              source: source,
            ),
          ),
        ),
      );
      await settleReaderImages(tester);
      expect(find.text('Offline'), findsOneWidget);
      source.offline = false;
      await tester.tap(find.text('Retry page'));
      await settleReaderImages(tester);
      expect(find.byKey(const ValueKey('page-image-0')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'rapid webtoon fling and reversal cancel obsolete visible demand',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final source = FixturePageSource()..hold = true;
      final reader = OpenReader(
        readerManifest(count: 200),
        source,
        ReaderLocator(50),
      );
      await mount(
        tester,
        reader,
        const ReadingSettings(mode: ReadingMode.webtoon),
        [],
      );
      await tester.pump();
      await tester.fling(
        find.byKey(const Key('webtoon-reader')),
        const Offset(0, -900),
        5000,
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.fling(
        find.byKey(const Key('webtoon-reader')),
        const Offset(0, 900),
        5000,
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(source.cancelled, isNotEmpty);
      expect(source.requests.length, lessThan(30));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(source.cancelled.length, source.requests.length);
    },
  );
}

Future<int> curlOverlayAlpha(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find
        .ancestor(
          of: find.byKey(const Key('reader-page-curl')),
          matching: find.byType(RepaintBoundary),
        )
        .first,
  );
  final image = await boundary.toImage();
  final pixels = await tester.runAsync(
    () => image.toByteData(format: ImageByteFormat.rawRgba),
  );
  image.dispose();
  return pixels!.getUint8(3);
}
