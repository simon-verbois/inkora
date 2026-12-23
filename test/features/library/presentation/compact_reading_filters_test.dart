import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/widgets/ink_dialogs.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_filters.dart';
import 'package:inkora/features/library/presentation/catalogue_filters_sheet.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/catalogue_fakes.dart';
import '../../../support/filter_choice.dart';
import '../../../support/home_navigation.dart';
import '../../../support/localized_app.dart';
import '../../../support/ui_harness.dart';

void main() {
  for (final (width, scale, locale, _) in [
    (320.0, 1.0, 'fr', true),
    (320.0, 2.0, 'fr', true),
    (375.0, 1.0, 'fr', true),
    (390.0, 1.0, 'fr', true),
    for (final locale in languageNames.keys) (390.0, 2.0, locale, true),
    (639.0, 1.0, 'fr', true),
    (640.0, 1.0, 'fr', false),
    (641.0, 1.0, 'fr', false),
    (800.0, 1.0, 'fr', false),
    (1280.0, 1.0, 'fr', false),
  ]) {
    testWidgets('Library reading filters fit $width / $scale / $locale', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final harness = await UiHarness.create(
        tester,
        resumeEntries: const [],
        preferences: UiPreferences(locale: locale),
        catalogue: [
          entry('library-a', kind: CatalogueKind.library),
          for (var i = 0; i < 80; i++)
            entry('series-$i', kind: CatalogueKind.series),
        ],
      );
      addTearDown(() => harness.close(tester));
      await harness.mount(tester, textScale: scale);
      // Filters belong to the catalogue of a library, not to Home.
      expect(find.byKey(const Key('catalogue-floating-filters')), findsNothing);
      await openLibraryChoice(tester);
      await tester.tap(find.byKey(const Key('library-choice-library-a')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reading-filter-menu')), findsNothing);
      final floating = find.byKey(const Key('catalogue-floating-filters'));
      expect(floating.hitTestable(), findsOneWidget);
      await tester.tap(floating);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reading-filter-menu')), findsNothing);
      await tester.drag(
        find.byKey(const Key('ink-sheet-handle')),
        const Offset(0, -844),
      );
      await tester.pumpAndSettle();
      for (final status in [
        ...ReadingStatus.values.map((v) => v.name),
        'downloaded',
      ]) {
        final choice = find.byKey(ValueKey('reading-filter-$status'));
        await tester.ensureVisible(choice);
        await tester.pumpAndSettle();
        expect(choice.hitTestable(), findsOneWidget);
        expect(tester.getSize(choice).height, greaterThanOrEqualTo(48));
        expect(tester.getRect(choice).right, lessThanOrEqualTo(width - 16));
      }
      await tester.ensureVisible(
        find.byKey(const Key('reading-filter-unread')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reading-filter-unread')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('reading-filter-downloaded')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reading-filter-downloaded')));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(1280, 800);
      tester.platformDispatcher.textScaleFactorTestValue = 1;
      await tester.pumpAndSettle();
      expect(
        choiceSelected(tester, find.byKey(const Key('reading-filter-unread'))),
        isTrue,
      );
      expect(
        choiceSelected(
          tester,
          find.byKey(const Key('reading-filter-downloaded')),
        ),
        isTrue,
      );
      await tester.tap(find.byKey(const Key('filters-apply')));
      await tester.pumpAndSettle();
      await tester.tap(floating);
      await tester.pumpAndSettle();
      expect(
        choiceSelected(tester, find.byKey(const Key('reading-filter-unread'))),
        isTrue,
      );
      expect(
        choiceSelected(
          tester,
          find.byKey(const Key('reading-filter-downloaded')),
        ),
        isTrue,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        harness.container
            .read(routerProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '/library/library-a',
      );
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    });
  }

  testWidgets(
    'compact choices retain metadata and independent download state',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      CatalogueFilterResult? result;
      await tester.pumpWidget(
        localizedApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showInkPopup<CatalogueFilterResult>(
                    context: context,
                    child: CatalogueFiltersSheet(
                      options: Future.value({
                        CatalogueFacet.genres: ['Adventure'],
                      }),
                      filters: MetadataFilters.from({
                        CatalogueFacet.genres: 'Adventure',
                      }, downloadedOnly: true),
                      showReadingFilters: true,
                    ),
                  );
                },
                child: const Text('Open filters'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open filters'));
      await tester.pumpAndSettle();
      final reading = find.byKey(const Key('reading-filter-inProgress'));
      final downloaded = find.byKey(const Key('reading-filter-downloaded'));
      final metadata = find.byKey(const Key('active-genres'));
      await tester.ensureVisible(reading);
      await tester.tap(reading);
      await tester.pumpAndSettle();
      expect(choiceSelected(tester, reading), isTrue);
      expect(choiceSelected(tester, downloaded), isTrue);
      expect(metadata, findsOneWidget);

      await tester.ensureVisible(downloaded);
      await tester.tap(downloaded);
      await tester.pumpAndSettle();
      expect(choiceSelected(tester, downloaded), isFalse);
      expect(choiceSelected(tester, reading), isTrue);
      await tester.tap(find.byKey(const Key('filters-apply')));
      await tester.pumpAndSettle();
      expect(result?.filters.values, {CatalogueFacet.genres: 'Adventure'});
      expect(result?.filters.readingStatus, ReadingStatus.inProgress);
      expect(result?.filters.downloadedOnly, isFalse);
    },
  );
}
