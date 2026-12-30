import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/widgets/ink_glass.dart';
import 'package:inkora/features/library/application/catalogue_providers.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/home_shelf.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/catalogue_fakes.dart';
import '../../../support/ui_harness.dart';

Future<UiHarness> _mount(
  WidgetTester tester, {
  required Map<HomeShelf, List<CatalogueItem>> shelves,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = await UiHarness.create(
    tester,
    resumeEntries: const [],
    overrides: [
      homeShelvesProvider.overrideWith((ref) => Stream.value(shelves)),
    ],
  );
  await harness.mount(tester);
  return harness;
}

void main() {
  testWidgets('All stacks the filled sections; each chip shows one', (
    tester,
  ) async {
    final harness = await _mount(
      tester,
      shelves: {
        HomeShelf.addedSeries: [
          entry('series-new', kind: CatalogueKind.series, title: 'New series'),
        ],
        HomeShelf.readBooks: [entry('book-read', title: 'Read volume')],
        HomeShelf.updatedSeries: const [],
      },
    );
    // Every section has a chip, in Komga's order, after All.
    for (final shelf in HomeShelf.values) {
      expect(
        find.byKey(ValueKey('home-filter-${shelf.name}'), skipOffstage: false),
        findsOneWidget,
      );
    }
    expect(find.byKey(const Key('home-filter-all')), findsOneWidget);
    expect(find.text('Recently added series'), findsWidgets);
    expect(find.byKey(const Key('home-shelf-addedSeries')), findsOneWidget);
    expect(find.byKey(const Key('home-shelf-readBooks')), findsOneWidget);
    // Empty and absent lists leave no section in All.
    expect(find.byKey(const Key('home-shelf-updatedSeries')), findsNothing);
    expect(find.byKey(const Key('home-shelf-addedBooks')), findsNothing);
    // No catalogue on Home.
    expect(find.byKey(const Key('catalogue-grid')), findsNothing);
    expect(find.byKey(const Key('catalogue-floating-filters')), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('home-filter-readBooks')));
    await tester.tap(find.byKey(const Key('home-filter-readBooks')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-shelf-readBooks')), findsOneWidget);
    expect(find.byKey(const Key('home-shelf-addedSeries')), findsNothing);

    // A chosen empty section says so instead of vanishing.
    await tester.ensureVisible(
      find.byKey(const Key('home-filter-updatedSeries')),
    );
    await tester.tap(find.byKey(const Key('home-filter-updatedSeries')));
    await tester.pumpAndSettle();
    expect(find.text('Nothing here yet'), findsOneWidget);
    await harness.close(tester);
  });

  testWidgets('a library page shows its catalogue alone', (tester) async {
    final harness = await _mount(tester, shelves: const {});
    harness.container.read(routerProvider).go('/library/library-a');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-filters')), findsNothing);
    expect(find.byKey(const Key('home-filter-all')), findsNothing);
    expect(find.text('Catalogue'), findsNothing);
    expect(find.text('Keep reading'), findsNothing);
    expect(find.byKey(const Key('catalogue-grid')), findsOneWidget);
    expect(find.byKey(const Key('catalogue-floating-filters')), findsOneWidget);
    await harness.close(tester);
  });

  testWidgets(
    'The Home filters hide on scrolling down and return on scrolling up',
    (tester) async {
      final harness = await _mount(
        tester,
        shelves: {
          HomeShelf.addedSeries: [
            for (var i = 0; i < 30; i++)
              entry(
                'series-$i',
                kind: CatalogueKind.series,
                title: 'Series $i',
              ),
          ],
        },
      );
      final filters = find.byKey(const Key('home-filters'));
      final rest = tester.getTopLeft(filters);
      final list = find.byType(CustomScrollView).first;
      // At the top they stay put, even when pulling past the top to refresh.
      await tester.drag(list, const Offset(0, 2000));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.getTopLeft(filters), rest);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(filters), rest);
      // Scrolling down slides them out of view.
      await tester.drag(list, const Offset(0, -500));
      // They fade on the way out rather than vanishing at once.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final leaving = tester
          .widget<InkGlassFade>(find.byType(InkGlassFade))
          .opacity;
      expect(leaving, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(filters).dy, lessThanOrEqualTo(rest.dy));
      // Scrolling back up brings them straight back.
      await tester.drag(list, const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(filters), rest);
      // And they are always there again at the very top.
      await tester.drag(list, const Offset(0, 3000));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(filters), rest);
      await harness.close(tester);
    },
  );
}
