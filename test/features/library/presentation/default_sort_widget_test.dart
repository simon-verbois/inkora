import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/settings/application/ui_preferences_provider.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/catalogue_fakes.dart';
import '../../../support/home_navigation.dart';
import '../../../support/ui_harness.dart';

void main() {
  final catalogue = [
    entry('library-a', kind: CatalogueKind.library, title: 'Shelf'),
    entry('s-alpha', kind: CatalogueKind.series, title: 'Alpha', modified: 1),
    entry('s-bravo', kind: CatalogueKind.series, title: 'Bravo', modified: 3),
    entry(
      's-charlie',
      kind: CatalogueKind.series,
      title: 'Charlie',
      modified: 2,
    ),
  ];

  /// Titles from top to bottom (the list layout stacks them).
  List<String> shown(WidgetTester tester) {
    final titles = ['Alpha', 'Bravo', 'Charlie'];
    final found = [
      for (final title in titles)
        if (find.text(title).evaluate().isNotEmpty) title,
    ];
    return found..sort(
      (a, b) => tester
          .getTopLeft(find.text(a).first)
          .dy
          .compareTo(tester.getTopLeft(find.text(b).first).dy),
    );
  }

  Future<UiHarness> open(WidgetTester tester, CatalogueSort sort) async {
    final harness = await UiHarness.create(
      tester,
      resumeEntries: const [],
      catalogue: catalogue,
      preferences: UiPreferences(
        catalogueListView: true,
        defaultCatalogueSort: sort,
      ),
    );
    await harness.mount(tester);
    await openLibraryChoice(tester);
    await tester.tap(find.byKey(const Key('library-choice-library-a')));
    await tester.pumpAndSettle();
    return harness;
  }

  Future<void> pickSort(WidgetTester tester, CatalogueSort sort) async {
    await tester.tap(find.byKey(const Key('catalogue-floating-filters')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('catalogue-sort')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is CheckedPopupMenuItem<CatalogueSort> && w.value == sort,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('filters-apply')));
    await tester.pumpAndSettle();
  }

  testWidgets('A library opens in A to Z unless a default is saved', (
    tester,
  ) async {
    final harness = await open(tester, CatalogueSort.title);
    expect(shown(tester), ['Alpha', 'Bravo', 'Charlie']);
    await harness.close(tester);
  });

  testWidgets('A library opens in the saved default sort', (tester) async {
    final harness = await open(tester, CatalogueSort.recentlyUpdated);
    expect(shown(tester), ['Bravo', 'Charlie', 'Alpha']);
    await harness.close(tester);
  });

  testWidgets('a changed default applies until the user picks a sort here', (
    tester,
  ) async {
    final harness = await open(tester, CatalogueSort.title);
    final store = await tester.runAsync(
      () => harness.container.read(uiPreferencesStoreProvider),
    );
    await tester.runAsync(
      () => store!.update(
        (p) => p.copyWith(defaultCatalogueSort: CatalogueSort.titleDescending),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 50));
    expect(shown(tester), ['Charlie', 'Bravo', 'Alpha']);

    // An explicit choice for this list wins over later default changes.
    await pickSort(tester, CatalogueSort.recentlyUpdated);
    expect(shown(tester), ['Bravo', 'Charlie', 'Alpha']);
    await tester.runAsync(
      () => store!.update(
        (p) => p.copyWith(defaultCatalogueSort: CatalogueSort.title),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 50));
    expect(shown(tester), ['Bravo', 'Charlie', 'Alpha']);
    await harness.close(tester);
  });
}
