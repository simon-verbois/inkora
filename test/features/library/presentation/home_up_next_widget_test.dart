import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/resume_entry.dart';
import 'package:inkora/features/library/presentation/reading_history_screen.dart';
import 'package:inkora/reader/presentation/reader_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/catalogue_fakes.dart';
import '../../../support/home_navigation.dart';
import '../../../support/ui_harness.dart';

/// The chips scroll sideways; bring one into view before tapping it.
Future<void> tapChip(WidgetTester tester, String key) async {
  final chip = find.byKey(Key(key));
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

void main() {
  for (final (size, scale) in [
    (const Size(390, 844), 1.0),
    (const Size(390, 844), 2.0),
    (const Size(800, 1280), 1.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets(
      'Home Keep reading, On deck chips and history at $size/$scale',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final reading = entry(
          'book-reading',
          title: 'Solo.Leveling.T03.FR',
          seriesId: 'series-a',
          number: 3,
        );
        final next = entry(
          'book-next',
          title: 'Atlas.Nine.T02.FR',
          seriesId: 'series-b',
          number: 2,
        );
        final harness = await UiHarness.create(
          tester,
          resumeEntries: [
            ResumeEntry(
              item: reading,
              seriesTitle: 'Solo Leveling',
              pageIndex: 9,
              pageCount: 20,
              fraction: 0,
            ),
            ResumeEntry(
              item: next,
              seriesTitle: 'Atlas Nine',
              pageIndex: 0,
              pageCount: 20,
              fraction: 0,
              pageKnown: false,
              onDeck: true,
            ),
          ],
          catalogue: [
            entry('library-a', kind: CatalogueKind.library),
            entry(
              'series-a',
              kind: CatalogueKind.series,
              title: 'Solo Leveling',
            ),
            entry('series-b', kind: CatalogueKind.series, title: 'Atlas Nine'),
            reading,
            next,
          ],
        );
        addTearDown(() => harness.close(tester));
        await harness.mount(tester, textScale: scale);
        final router = harness.container.read(routerProvider);

        // All lists Keep reading, then On deck, as separate sections.
        final resume = find.byKey(const Key('home-reading-grid'));
        final onDeck = find.byKey(const Key('home-on-deck-grid'));
        expect(resume, findsOneWidget);
        expect(onDeck, findsOneWidget);
        expect(find.byKey(const Key('home-filter-onDeck')), findsOneWidget);
        expect(
          find.descendant(of: resume, matching: find.text('Solo Leveling')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: resume,
            matching: find.text('Solo.Leveling.T03.FR'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: resume, matching: find.text('Atlas Nine')),
          findsNothing,
        );
        expect(
          find.descendant(of: onDeck, matching: find.text('Atlas Nine')),
          findsOneWidget,
        );

        await tapChip(tester, 'home-filter-onDeck');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('resume-book-next')), findsOneWidget);
        expect(find.byKey(const ValueKey('resume-book-reading')), findsNothing);
        await tapChip(tester, 'home-filter-keepReading');
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('resume-book-reading')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('resume-book-next')), findsNothing);
        await tapChip(tester, 'home-filter-all');
        await tester.pumpAndSettle();

        // View all opens the reading history; Back returns Home.
        await tapHomeAction(tester, 'history');
        await tester.pumpAndSettle();
        expect(find.byType(ReadingHistoryScreen), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, '/');

        // Continue reading cards still open the book directly.
        final resumeCard = find.byKey(const ValueKey('resume-book-reading'));
        await tester.ensureVisible(resumeCard);
        await tester.pumpAndSettle();
        await tester.tap(resumeCard);
        await tester.pumpAndSettle();
        expect(
          tester.widget<ReaderScreen>(find.byType(ReaderScreen)).bookId,
          'book-reading',
        );
        router.pop();
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, '/');
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }
}
