import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/resume_entry.dart';
import 'package:inkora/features/library/presentation/catalogue_screen.dart';
import 'package:inkora/features/settings/presentation/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/catalogue_fakes.dart';
import '../../../support/home_navigation.dart';
import '../../../support/ui_harness.dart';

void main() {
  testWidgets(
    'a dedicated library scopes the catalogue and Home keeps the reading positions',
    (tester) async {
      final books = [
        entry('a', seriesId: 'series-a', libraryId: 'library-a'),
        entry('b', seriesId: 'series-b', libraryId: 'library-b'),
      ];
      final harness = await UiHarness.create(
        tester,
        resumeEntries: [
          for (final book in books)
            ResumeEntry(item: book, pageIndex: 2, pageCount: 20, fraction: 0),
        ],
      );
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      final first = find.byKey(const ValueKey('resume-a'));
      final second = find.byKey(const ValueKey('resume-b'));
      expect(first, findsOneWidget);
      expect(second, findsOneWidget);

      await openLibraryChoice(tester);
      await tester.tap(find.byKey(const Key('library-choice-library-b')));
      await tester.pumpAndSettle();
      // A library shows its catalogue alone: no reading sections.
      expect(first, findsNothing);
      expect(second, findsNothing);
      expect(find.byKey(const Key('home-filter-all')), findsNothing);
      expect(find.text('Atlas Nine'), findsOneWidget);
      expect(find.text('Moonlit District'), findsNothing);

      await tester.tap(find.byKey(const Key('open-home')));
      await tester.pumpAndSettle();
      expect(first, findsOneWidget);
      expect(second, findsOneWidget);
      await harness.close(tester);
    },
  );

  for (final size in [const Size(390, 844), const Size(1200, 800)]) {
    testWidgets(
      'library is one retained home through alias and rapid tabs at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final harness = await UiHarness.create(
          tester,
          resumeEntries: [],
          catalogue: [
            for (var i = 0; i < 250; i++)
              entry(
                'series-$i',
                kind: CatalogueKind.series,
                title: 'Series ${i.toString().padLeft(3, '0')}',
              ),
          ],
        );
        addTearDown(() => harness.close(tester));
        await harness.mount(tester);
        final router = harness.container.read(routerProvider);
        final screen = tester.state(find.byType(CatalogueScreen));
        router.go('/libraries');
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, '/');
        expect(tester.state(find.byType(CatalogueScreen)), same(screen));
        final scroll = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        scroll.position.jumpTo(600);
        await tester.pumpAndSettle();
        final offset = scroll.position.pixels;
        router.go('/settings/appearance');
        await tester.pumpAndSettle();
        for (final branch in [
          'libraries',
          'downloads',
          'libraries',
          'downloads',
          'libraries',
        ]) {
          await openHomeDestination(tester, branch);
          await tester.pump(const Duration(milliseconds: 35));
          expect(tester.takeException(), isNull);
        }
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(CatalogueScreen)), same(screen));
        expect(scroll.position.pixels, closeTo(offset, .1));
        await openHomeDestination(tester, 'settings');
        await tester.pumpAndSettle();
        expect(
          tester.widget<SettingsScreen>(find.byType(SettingsScreen)).section,
          null,
        );
        expect(find.byKey(const Key('navigation-home')), findsNothing);
        expect(
          find.byKey(const Key('floating-navigation-panel')),
          findsNothing,
        );
        // Settings keeps the navigation bar.
        expect(find.byKey(const Key('open-downloads')), findsOneWidget);
        await harness.close(tester);
      },
    );
  }
}
