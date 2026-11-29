import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/widgets/ink_settings_section.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_metadata.dart';
import 'package:inkora/features/library/presentation/book_cover.dart';
import 'package:inkora/features/library/presentation/book_detail_screen.dart';
import 'package:inkora/features/library/presentation/series_header.dart';
import 'package:inkora/features/settings/data/ui_preferences_store.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';

import '../../support/catalogue_fakes.dart';
import '../../support/onboarding_visuals.dart';
import '../../support/ui_harness.dart';

const metadata = CatalogueMetadata(
  genres: ['Fantasy'],
  tags: ['Fixture tag'],
  language: 'fr',
  publisher: 'Fixture Press',
  releaseDate: '2024-03-01',
  isbn: '9780000000002',
  status: 'ENDED',
  mediaType: 'application/x-cbz',
  ageRating: 16,
  readingDirection: 'LEFT_TO_RIGHT',
  links: [CatalogueLink('Fixture website', 'https://example.test')],
  authors: [
    CatalogueAuthor('Writer Name', 'writer'),
    CatalogueAuthor('Artist Name', 'penciller'),
  ],
);

void main() {
  setUpAll(loadOnboardingFonts);

  test('optional sections start hidden and persist independently', () {
    for (final value in [
      const UiPreferences(),
      UiPreferences.fromJson({}),
      UiPreferences.fromJson({'hideTags': false, 'hiddenMetadata': <String>[]}),
    ]) {
      expect(value.showGenres, isFalse);
      expect(value.showPublicationDetails, isFalse);
    }
    for (final (genres, details) in [
      (true, false),
      (false, true),
      (true, true),
    ]) {
      final value = UiPreferences(
        showGenres: genres,
        showPublicationDetails: details,
      );
      for (final restored in [
        UiPreferences.fromJson(value.toJson()),
        value.copyWith(locale: 'fr'),
      ]) {
        expect(restored.showGenres, genres);
        expect(restored.showPublicationDetails, details);
      }
    }
  });

  for (final locale in AppStrings.supportedLocales) {
    testWidgets(
      'two metadata switches start off and persist in ${locale.languageCode}/200%',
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
        const capture = Key('metadata-capture');
        await harness.mount(tester, textScale: 2, captureKey: capture);
        harness.container.read(routerProvider).go('/settings/appearance');
        await tester.pumpAndSettle();

        final strings = AppStrings(locale.languageCode);
        final section = find.byWidgetPredicate(
          (widget) =>
              widget is InkSettingsSection &&
              widget.title == 'Visible metadata',
        );
        final genres = find.byKey(const Key('metadata-genres'));
        final details = find.byKey(const Key('metadata-publication-details'));
        await tester.scrollUntilVisible(genres, 300);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: section, matching: find.byType(SwitchListTile)),
          findsNWidgets(2),
        );
        expect(find.text(strings.text('Genres')), findsOneWidget);
        expect(find.text(strings.text('Publication details')), findsOneWidget);
        expect(tester.widget<SwitchListTile>(genres).value, isFalse);
        expect(tester.widget<SwitchListTile>(details).value, isFalse);

        if (locale.languageCode == 'fr') {
          await tester.ensureVisible(
            find.text(strings.text('Visible metadata')),
          );
          await tester.pumpAndSettle();
          await captureOnboarding(
            tester,
            find.byKey(capture),
            'optional-metadata-fr',
          );
        }

        await tester.ensureVisible(genres);
        await tester.tap(genres);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(genres).value, isTrue);
        expect(tester.widget<SwitchListTile>(details).value, isFalse);
        await tester.ensureVisible(details);
        await tester.tap(details);
        await tester.pumpAndSettle();
        final saved = (await tester.runAsync(
          () => UiPreferencesStore(harness.database).watch().first,
        ))!;
        expect(saved.showGenres, isTrue);
        expect(saved.showPublicationDetails, isTrue);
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
    testWidgets(
      'optional sections and full synopsis behave independently for $kind at $size',
      (tester) async {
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

        final requests =
            (harness.repository.remote as FakeCatalogueRemote).calls;
        final store = UiPreferencesStore(harness.database);
        for (final (genres, details) in [
          (false, false),
          (true, false),
          (false, true),
          (true, true),
          (false, false),
        ]) {
          await tester.runAsync(
            () => store.update(
              (p) => p.copyWith(
                showGenres: genres,
                showPublicationDetails: details,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Fantasy'), genres ? findsOneWidget : findsNothing);
          for (final text in [
            'Writer Name',
            'Fixture Press',
            'Fixture tag',
            'Fixture website',
            'Publication details',
          ]) {
            expect(find.text(text), details ? findsOneWidget : findsNothing);
          }
          final hero = kind == CatalogueKind.series
              ? find.byType(SeriesHero)
              : find.byType(BookDetailHero);
          expect(
            find.descendant(of: hero, matching: find.byType(BookCover)),
            findsOneWidget,
          );
          expect(find.text('Writer Name, Artist Name'), findsOneWidget);
          expect(find.text('Fixture title'), findsWidgets);
          if (kind == CatalogueKind.series) {
            expect(find.byKey(const Key('series-count')), findsOneWidget);
            expect(
              find.byKey(const Key('series-status')),
              details ? findsOneWidget : findsNothing,
            );
          }
          final synopsis = tester.widget<Text>(
            find.byKey(const Key('series-synopsis')),
          );
          expect(synopsis.data, summary);
          expect(synopsis.maxLines, genres || details ? isNotNull : isNull);
          expect(
            find.byKey(const Key('detail-summary-toggle')),
            genres || details ? findsOneWidget : findsNothing,
          );
        }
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
      },
    );
  }
}
