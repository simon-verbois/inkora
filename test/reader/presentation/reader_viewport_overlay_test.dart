import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_viewport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/reader_fakes.dart';
import '../../support/reader_widget_support.dart';

void main() {
  testWidgets('save failure banner clears after the next successful save', (
    tester,
  ) async {
    var failures = 1;
    final saved = <ReaderLocator>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReaderViewport(
            reader: OpenReader(
              readerManifest(count: 6),
              FixturePageSource(),
              ReaderLocator(0),
            ),
            settings: const ReadingSettings(
              layout: ReadingLayout.single,
              pageAnimation: false,
            ),
            saveLocator: (locator) async {
              if (failures-- > 0) throw StateError('disk full');
              saved.add(locator);
            },
          ),
        ),
      ),
    );
    await settleReaderImages(tester);
    const banner = 'Reading position could not be saved.';
    expect(find.text(banner), findsNothing);
    await tester.tap(find.byTooltip('Next page'));
    await settleReaderImages(tester);
    expect(find.text(banner), findsOneWidget);
    await tester.tap(find.byTooltip('Next page'));
    await settleReaderImages(tester);
    expect(saved.single.pageIndex, 2);
    expect(find.text(banner), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final mode in [ReadingMode.comics, ReadingMode.webtoon]) {
    testWidgets('$mode controls overlay toggles without rebuilding pages', (
      tester,
    ) async {
      final controls = ValueNotifier(false);
      addTearDown(controls.dispose);
      final saved = <ReaderLocator>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReaderViewport(
              reader: OpenReader(
                readerManifest(count: 12),
                FixturePageSource(),
                ReaderLocator(2, .25),
              ),
              settings: ReadingSettings(mode: mode, pageAnimation: false),
              controls: controls,
              onToggleControls: () => controls.value = !controls.value,
              saveLocator: (locator) async => saved.add(locator),
            ),
          ),
        ),
      );
      await settleReaderImages(tester);
      final pages = find.byKey(
        Key(mode == ReadingMode.webtoon ? 'webtoon-reader' : 'paged-reader'),
      );
      final before = tester.widget(pages);
      final writes = saved.length;
      for (final visible in [true, false, true]) {
        controls.value = visible;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const Key('reader-page-slider')),
          visible ? findsOneWidget : findsNothing,
        );
        expect(tester.widget(pages), same(before));
      }
      expect(saved.length, writes);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('webtoon rebuilds do not report an unchanged position', (
    tester,
  ) async {
    final positions = <ReaderLocator>[];
    final saved = <ReaderLocator>[];
    final reader = OpenReader(
      readerManifest(count: 12),
      FixturePageSource(),
      ReaderLocator(3, .4),
    );
    Future<void> mount(bool controlsVisible) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReaderViewport(
            reader: reader,
            settings: const ReadingSettings(mode: ReadingMode.webtoon),
            controlsVisible: controlsVisible,
            onLocatorChanged: positions.add,
            saveLocator: (locator) async => saved.add(locator),
          ),
        ),
      ),
    );
    await mount(false);
    await settleReaderImages(tester);
    final reported = positions.length;
    final writes = saved.length;
    // A plain bool rebuilds the whole viewport, including the webtoon list.
    for (final visible in [true, false, true, false]) {
      await mount(visible);
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(positions.length, reported);
    expect(saved.length, writes);
    final list = tester.widget<ListView>(
      find.byKey(const Key('webtoon-reader')),
    );
    list.controller!.jumpTo(list.controller!.offset + 120);
    await tester.pump(const Duration(milliseconds: 300));
    expect(positions.length, greaterThan(reported));
    expect(saved.length, greaterThan(writes));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
