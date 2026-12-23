import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/presentation/catalogue_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/catalogue_fakes.dart';
import '../../../support/home_navigation.dart';
import '../../../support/polling.dart';
import '../../../support/ui_harness.dart';

void main() {
  for (final status in ['unread', 'completed', 'downloaded']) {
    testWidgets(
      'A library preserves scroll through the $status filter and empty results',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final harness = await UiHarness.create(
          tester,
          resumeEntries: const [],
          catalogue: [
            entry('library-a', kind: CatalogueKind.library),
            for (var i = 0; i < 180; i++)
              entry(
                'series-$i',
                kind: CatalogueKind.series,
                title: 'Series $i',
              ),
          ],
        );
        addTearDown(() => harness.close(tester));
        await harness.mount(tester);
        await openLibraryChoice(tester);
        await tester.tap(find.byKey(const Key('library-choice-library-a')));
        await tester.pumpAndSettle();
        final scroll = find.descendant(
          of: find.byType(CatalogueScreen),
          matching: find.byType(CustomScrollView),
        );
        await tester.drag(scroll, const Offset(0, -550));
        await tester.pumpAndSettle();
        final position = tester
            .state<ScrollableState>(
              find
                  .descendant(of: scroll, matching: find.byType(Scrollable))
                  .first,
            )
            .position;
        final before = position.pixels;
        expect(before, greaterThan(0));
        await tester.tap(find.byKey(const Key('catalogue-floating-filters')));
        await tester.pumpAndSettle();
        final choice = find.byKey(ValueKey('reading-filter-$status'));
        await tester.ensureVisible(choice);
        await tester.pumpAndSettle();
        await tester.tap(choice);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('filters-apply')));
        await settleAsync(tester, delay: const Duration(milliseconds: 80));
        expect(position.pixels, closeTo(before, 1));
        expect(find.byKey(const Key('home-header')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }
}
