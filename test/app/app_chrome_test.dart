import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/widgets/ink_segmented.dart';
import 'package:inkora/app/widgets/ink_surface.dart';
import 'package:inkora/features/library/presentation/catalogue_grid.dart';
import 'package:inkora/features/library/presentation/catalogue_screen.dart';
import 'package:inkora/features/settings/data/ui_preferences_store.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../support/home_navigation.dart';
import '../support/ui_harness.dart';

void main() {
  testWidgets('search retains library selection and its filter/view controls', (
    tester,
  ) async {
    final harness = await UiHarness.create(tester);
    addTearDown(() => harness.close(tester));
    await harness.mount(tester);
    final search = find.byType(CatalogueScreen);
    // Search and filters live in the shell's bottom bar; the Filters sheet
    // holds the library choice.
    expect(find.byKey(const Key('catalogue-floating-actions')), findsOneWidget);
    expect(find.byKey(const Key('catalogue-floating-library')), findsNothing);
    await openLibraryChoice(tester);
    await tester.tap(find.text('Graphic novels').last);
    await tester.pumpAndSettle();
    // The Filters sheet comes back, scoped to the new library.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('expanded-search'));
    if (find
        .byKey(const Key('open-search'))
        .hitTestable()
        .evaluate()
        .isNotEmpty) {
      await tester.tap(find.byKey(const Key('open-search')).hitTestable().last);
      await tester.pumpAndSettle();
    }
    await tester.enterText(field, 'Moonlit');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: search, matching: find.text('Moonlit District')),
      findsNothing,
    );
    if (find
        .byKey(const Key('open-search'))
        .hitTestable()
        .evaluate()
        .isNotEmpty) {
      await tester.tap(find.byKey(const Key('open-search')).hitTestable().last);
      await tester.pumpAndSettle();
    }
    await tester.enterText(field, 'Atlas');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('search-results')),
        matching: find.text('Atlas Nine'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets(
    'typing coalesces grid rebuilds and ignores an unchanged trimmed term',
    (tester) async {
      final harness = await UiHarness.create(tester);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      final search = find.byType(CatalogueScreen);
      final field = find.byKey(const Key('expanded-search'));
      final grid = find.descendant(
        of: search,
        matching: find.byType(CatalogueGrid),
      );
      // Opening the overlay lets Back close it first (one route-scope update).
      // After that, not even the first keystroke rebuilds the screen: the
      // search field owns its clear button (no empty/non-empty setState).
      await tester.tap(find.byKey(const Key('open-search')).hitTestable().last);
      await tester.pumpAndSettle();
      final before = tester.widget<CatalogueGrid>(grid);
      for (final term in ['A', 'At', 'Atl', 'Atlas']) {
        await tester.enterText(field, term);
        await tester.pump(const Duration(milliseconds: 20));
        expect(tester.widget<CatalogueGrid>(grid), same(before));
      }
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      final after = tester.widget<CatalogueGrid>(grid);
      expect(after, isNot(same(before)));
      if (find
          .byKey(const Key('open-search'))
          .hitTestable()
          .evaluate()
          .isNotEmpty) {
        await tester.tap(
          find.byKey(const Key('open-search')).hitTestable().last,
        );
        await tester.pumpAndSettle();
      }
      await tester.enterText(field, ' Atlas ');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(tester.widget<CatalogueGrid>(grid), same(after));
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets(
    'Home counts save independently and opacity has a fixed surface',
    (tester) async {
      final harness = await UiHarness.create(tester);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      harness.container.read(routerProvider).go('/settings/library-display');
      await tester.pumpAndSettle();
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      final store = UiPreferencesStore(harness.database);
      InkSegmented<int> selector(String name) =>
          tester.widget<InkSegmented<int>>(find.byKey(Key(name)));
      await tester.scrollUntilVisible(
        find.byKey(const Key('home-portrait-columns')),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('settings-page-content')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      selector('home-portrait-columns').onChanged!(4);
      await tester.pumpAndSettle();
      var saved = (await tester.runAsync(() => store.watch().first))!;
      expect(saved.homePortraitColumns, 4);
      expect(saved.homeLandscapeColumns, 6);
      selector('home-landscape-columns').onChanged!(7);
      await tester.pumpAndSettle();
      saved = (await tester.runAsync(() => store.watch().first))!;
      expect(saved.homePortraitColumns, 4);
      expect(saved.homeLandscapeColumns, 7);
      expect(find.byKey(const Key('panel-opacity')), findsNothing);
      for (final element in find.byType(InkOverlaySurface).evaluate()) {
        final surface = tester.widget<InkSurface>(
          find
              .descendant(
                of: find.byElementPredicate((e) => e == element),
                matching: find.byType(InkSurface),
              )
              .first,
        );
        expect(surface.opacity, .96);
      }
      expect(tester.widget<MaterialApp>(find.byType(MaterialApp)), same(app));
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets(
    'reopened setup can exit without changing its completion or preferences',
    (tester) async {
      final harness = await UiHarness.create(
        tester,
        preferences: const UiPreferences(
          homePortraitColumns: 4,
          homeLandscapeColumns: 5,
        ),
      );
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      final router = harness.container.read(routerProvider);
      router.go('/setup?edit=true');
      await tester.pumpAndSettle();
      expect(find.byType(CloseButton), findsNothing);
      final back = find.byKey(const Key('setup-back'));
      await tester.scrollUntilVisible(
        back,
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('setup-introduction-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(back);
      await tester.pumpAndSettle();
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/settings');
      final saved = await tester.runAsync(
        () => UiPreferencesStore(harness.database).watch().first,
      );
      expect(saved!.setupCompleted, isTrue);
      expect(saved.homePortraitColumns, 4);
      expect(saved.homeLandscapeColumns, 5);
      router.go('/setup?edit=true');
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/settings');
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );
}
