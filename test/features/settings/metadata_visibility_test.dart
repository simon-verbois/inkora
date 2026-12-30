import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_metadata.dart';
import 'package:inkora/features/library/presentation/book_cover.dart';
import 'package:inkora/features/library/presentation/book_detail_screen.dart';
import 'package:inkora/features/library/presentation/series_header.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/catalogue_fakes.dart';
import '../../support/ui_harness.dart';

const metadata = CatalogueMetadata(
  genres: ['Fantasy'],
  tags: ['Fixture tag'],
  language: 'fr',
  publisher: 'Fixture Press',
  releaseDate: '2024-03-01',
  isbn: '9780000000002',
  status: 'ENDED',
  mediaType: 'application/epub+zip',
  ageRating: 16,
  readingDirection: 'LEFT_TO_RIGHT',
  links: [CatalogueLink('Fixture website', 'https://example.test')],
  authors: [
    CatalogueAuthor('Writer Name', 'writer'),
    CatalogueAuthor('Artist Name', 'penciller'),
  ],
);

void main() {
  test('retired metadata switches are ignored in saved preferences', () {
    for (final value in [
      const UiPreferences(),
      UiPreferences.fromJson({}),
      UiPreferences.fromJson({'hideTags': false, 'hiddenMetadata': <String>[]}),
      // Saved by versions that still had the metadata switches.
      UiPreferences.fromJson({
        'showGenres': true,
        'showPublicationDetails': true,
      }),
    ]) {
      final json = value.toJson();
      expect(json.containsKey('showGenres'), isFalse);
      expect(json.containsKey('showPublicationDetails'), isFalse);
    }
  });

  for (final locale in AppStrings.supportedLocales) {
    testWidgets(
      'appearance settings have no metadata switches in ${locale.languageCode}/200%',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final harness = await UiHarness.create(
          tester,
          preferences: UiPreferences(locale: locale.languageCode),
        );
        addTearDown(() => harness.close(tester));
        await harness.mount(tester, textScale: 2);
        harness.container.read(routerProvider).go('/settings/appearance');
        await tester.pumpAndSettle();
        final strings = AppStrings(locale.languageCode);
        expect(find.byKey(const Key('metadata-genres')), findsNothing);
        expect(
          find.byKey(const Key('metadata-publication-details')),
          findsNothing,
        );
        expect(find.text(strings.text('Publication details')), findsNothing);
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }

  for (final (kind, size) in [
    (CatalogueKind.series, const Size(390, 844)),
    (CatalogueKind.series, const Size(1280, 800)),
    (CatalogueKind.book, const Size(390, 844)),
  ]) {
    testWidgets('essential metadata and full synopsis for $kind at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final summary = List.filled(
        20,
        'Fixture synopsis with several sentences.',
      ).join(' ');
      final harness = await UiHarness.create(
        tester,
        catalogue: [
          const CatalogueItem(
            kind: CatalogueKind.library,
            id: 'library-a',
            title: 'Library',
          ),
          CatalogueItem(
            kind: kind,
            id: 'series-a',
            libraryId: 'library-a',
            title: 'Fixture title',
            summary: summary,
            metadata: metadata,
          ),
        ],
      );
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      harness.container
          .read(routerProvider)
          .go('/catalogue/${kind.name}/series-a');
      await tester.pumpAndSettle();

      final requests = (harness.repository.remote as FakeCatalogueRemote).calls;
      expect(find.text('Fantasy'), findsOneWidget);
      final hero = kind == CatalogueKind.series
          ? find.byType(SeriesHero)
          : find.byType(BookDetailHero);
      // Compact series pages show the cover as artwork behind the title.
      final art = find.byKey(const Key('series-hero-art'));
      expect(
        art.evaluate().isEmpty
            ? find.descendant(of: hero, matching: find.byType(BookCover))
            : art,
        findsOneWidget,
      );
      expect(find.text('Fixture title'), findsWidgets);
      if (kind == CatalogueKind.series) {
        // The byline shows the writer; no publication facts on the page.
        expect(find.text('Writer Name'), findsOneWidget);
        for (final text in ['Artist Name', 'Fixture Press', '2024']) {
          expect(find.text(text), findsNothing);
        }
        expect(find.byKey(const Key('series-count')), findsOneWidget);
        expect(find.byKey(const Key('series-status')), findsOneWidget);
        expect(find.byTooltip('Fixture website'), findsNothing);
        for (final text in [
          'Publication details',
          'Fixture tag',
          '9780000000002',
        ]) {
          expect(find.text(text), findsNothing);
        }
      } else {
        // A book shows the writer as byline; its facts, other credits and
        // websites are behind the details button.
        expect(find.text('Writer Name'), findsOneWidget);
        for (final text in [
          'Fixture Press',
          '2024',
          'Artist Name',
          '9780000000002',
          'Fixture tag',
        ]) {
          expect(find.text(text), findsNothing);
        }
        final button = find.byKey(const Key('book-details-button'));
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        final sheet = find.byKey(const Key('book-details-sheet'));
        for (final text in [
          'Artist Name',
          '9780000000002',
          'Fixture tag',
          '2024-03-01',
        ]) {
          expect(
            find.descendant(of: sheet, matching: find.text(text)),
            findsOneWidget,
          );
        }
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
      }
      final synopsis = tester.widget<Text>(
        find.byKey(const Key('series-synopsis')),
      );
      expect(synopsis.data, summary);
      // Only the phone series page folds its synopsis.
      expect(
        synopsis.maxLines,
        kind == CatalogueKind.series && size.width < 840 ? 3 : null,
      );
      final raw = (await tester.runAsync(
        () => harness.repository.store.item(kind, 'series-a').first,
      ))!;
      expect(raw.metadata.toJson(), metadata.toJson());
      expect(
        (harness.repository.remote as FakeCatalogueRemote).calls,
        requests,
      );
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    });
  }
}
