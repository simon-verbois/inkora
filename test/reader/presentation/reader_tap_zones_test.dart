import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/domain/gesture_zones.dart';
import 'package:inkora/reader/domain/reader_device_preferences.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_gesture_guard.dart';
import 'package:inkora/reader/presentation/reader_viewport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/reader_fakes.dart';
import '../../support/reader_widget_support.dart';

void main() {
  Future<
    ({
      List<ReaderLocator> saved,
      List<int> toggles,
      ValueNotifier<int> rebuilds,
    })
  >
  mount(
    WidgetTester tester, {
    required ReaderDevicePreferences device,
    ReadingSettings settings = const ReadingSettings(
      layout: ReadingLayout.single,
      pageAnimation: false,
    ),
    int start = 2,
    VoidCallback? onStart,
  }) async {
    final saved = <ReaderLocator>[];
    final toggles = <int>[];
    final rebuilds = ValueNotifier(0);
    addTearDown(rebuilds.dispose);
    tester.view
      ..physicalSize = const Size(800, 1200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReaderViewport(
            reader: OpenReader(
              readerManifest(count: 8),
              FixturePageSource(),
              ReaderLocator(start),
            ),
            settings: settings,
            device: device,
            onStart: onStart,
            onToggleControls: () => toggles.add(toggles.length),
            saveLocator: (locator) async => saved.add(locator),
          ),
        ),
      ),
    );
    await settleReaderImages(tester);
    return (saved: saved, toggles: toggles, rebuilds: rebuilds);
  }

  Future<void> tapAt(WidgetTester tester, double x, double y) async {
    await tester.tapAt(Offset(x, y));
    await settleReaderImages(tester);
  }

  const turnPages = ReaderDevicePreferences(edgeTap: ReaderEdgeTap.turnPage);

  testWidgets('by default every tap toggles the controls and never turns', (
    tester,
  ) async {
    final m = await mount(tester, device: const ReaderDevicePreferences());
    for (final x in [100.0, 400.0, 700.0]) {
      await tapAt(tester, x, 600);
    }
    expect(m.toggles, hasLength(3));
    expect(m.saved, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('edge taps turn pages and the centre toggles the controls', (
    tester,
  ) async {
    final m = await mount(tester, device: turnPages);
    await tapAt(tester, 700, 600);
    expect(m.saved.last.pageIndex, 3);
    await tapAt(tester, 100, 600);
    expect(m.saved.last.pageIndex, 2);
    expect(m.toggles, isEmpty);
    await tapAt(tester, 400, 600);
    expect(m.toggles, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reversed sides and right-to-left both flip the direction', (
    tester,
  ) async {
    final reversed = await mount(
      tester,
      device: turnPages.copyWith(reverseEdgeTaps: true),
    );
    await tapAt(tester, 700, 600);
    expect(reversed.saved.last.pageIndex, 1);
    await tester.pumpWidget(const SizedBox.shrink());

    final rtl = await mount(
      tester,
      device: turnPages,
      settings: const ReadingSettings(
        direction: ReadingDirection.rightToLeft,
        layout: ReadingLayout.single,
        pageAnimation: false,
      ),
    );
    await tapAt(tester, 100, 600);
    expect(rtl.saved.last.pageIndex, 3, reason: 'RTL advances on the left');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a back tap on the first page hands off to the previous volume', (
    tester,
  ) async {
    var previous = 0;
    await mount(tester, device: turnPages, start: 0, onStart: () => previous++);
    await tapAt(tester, 100, 600);
    expect(previous, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an edge tap runs the page curl and lands on the next page', (
    tester,
  ) async {
    final m = await mount(
      tester,
      device: turnPages,
      settings: const ReadingSettings(layout: ReadingLayout.single),
    );
    await tester.tapAt(const Offset(700, 600));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byKey(const Key('reader-page-curl')),
      findsOneWidget,
      reason: 'the curl layer is part of the paged reader',
    );
    await settleReaderImages(tester);
    expect(m.saved.last.pageIndex, 3);
    expect(m.toggles, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('taps inside the reserved system-back bands are ignored', (
    tester,
  ) async {
    final saved = <ReaderLocator>[];
    tester.view
      ..physicalSize = const Size(800, 1200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReaderGestureGuard(
            zones: GestureZones.forPreset(GesturePreset.systemNavigation),
            child: ReaderViewport(
              reader: OpenReader(
                readerManifest(count: 8),
                FixturePageSource(),
                ReaderLocator(2),
              ),
              settings: const ReadingSettings(
                layout: ReadingLayout.single,
                pageAnimation: false,
              ),
              device: turnPages,
              saveLocator: (locator) async => saved.add(locator),
            ),
          ),
        ),
      ),
    );
    await settleReaderImages(tester);
    await tapAt(tester, 10, 600);
    expect(saved, isEmpty, reason: 'inside the 32 dp left back band');
    await tapAt(tester, 100, 600);
    expect(saved.last.pageIndex, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('webtoon edge taps use the top and bottom bands', (tester) async {
    final m = await mount(
      tester,
      device: turnPages,
      settings: const ReadingSettings(mode: ReadingMode.webtoon),
    );
    await tapAt(tester, 400, 1150);
    expect(m.saved.last.pageIndex, greaterThan(2));
    await tapAt(tester, 400, 600);
    expect(m.toggles, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('edge taps never rebuild the page stack', (tester) async {
    final m = await mount(tester, device: turnPages);
    final pages = find.byKey(const Key('paged-reader'));
    final before = tester.widget(pages);
    await tapAt(tester, 400, 600);
    expect(tester.widget(pages), same(before));
    expect(m.toggles, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  /// The visible spread (page index 2) owns the zoom; neighbours stay at 1.
  double zoomOf(WidgetTester tester) => tester
      .widget<InteractiveViewer>(
        find.descendant(
          of: find.byKey(const ValueKey(2)),
          matching: find.byType(InteractiveViewer),
        ),
      )
      .transformationController!
      .value
      .getMaxScaleOnAxis();

  const doubleTap = ReaderDevicePreferences(doubleTapZoom: true);

  testWidgets('double tap zooms in, then back to fit, without toggling', (
    tester,
  ) async {
    final m = await mount(tester, device: doubleTap);
    expect(zoomOf(tester), 1);
    await tester.tapAt(const Offset(300, 500));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(305, 505));
    await tester.pumpAndSettle();
    expect(zoomOf(tester), closeTo(2.5, .01));
    await tester.tapAt(const Offset(300, 500));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(305, 505));
    await tester.pumpAndSettle();
    expect(zoomOf(tester), closeTo(1, .01));
    expect(m.toggles, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'with double tap on, a single tap still toggles after the window',
    (tester) async {
      final m = await mount(tester, device: doubleTap);
      await tester.tapAt(const Offset(400, 600));
      await tester.pump(const Duration(milliseconds: 100));
      expect(m.toggles, isEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      expect(m.toggles, hasLength(1));
      expect(zoomOf(tester), 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('when zoomed, edge taps do not turn the page', (tester) async {
    final m = await mount(
      tester,
      device: turnPages.copyWith(doubleTapZoom: true),
    );
    await tester.tapAt(const Offset(400, 600));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(402, 602));
    await tester.pumpAndSettle();
    expect(zoomOf(tester), greaterThan(2));
    await tester.tapAt(const Offset(700, 600));
    await tester.pump(const Duration(milliseconds: 500));
    expect(m.saved, isEmpty);
    expect(
      m.toggles,
      hasLength(1),
      reason: 'zoomed pages keep their controls tap',
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'double tap off by default: two taps toggle twice and never zoom',
    (tester) async {
      final m = await mount(tester, device: const ReaderDevicePreferences());
      await tester.tapAt(const Offset(400, 600));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(402, 602));
      await tester.pump(const Duration(milliseconds: 400));
      expect(m.toggles, hasLength(2));
      expect(zoomOf(tester), 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
