import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_metadata.dart';
import 'package:inkora/features/library/domain/info_card.dart';
import 'package:inkora/features/library/presentation/info_card.dart';
import 'package:inkora/features/library/presentation/series_about.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/localized_app.dart';

CatalogueItem _item(
  CatalogueMetadata metadata, {
  CatalogueKind kind = CatalogueKind.series,
  int itemCount = 0,
  int pageCount = 0,
}) => CatalogueItem(
  kind: kind,
  id: 'a',
  title: 'A',
  itemCount: itemCount,
  pageCount: pageCount,
  metadata: metadata,
);

void main() {
  final strings = AppStrings('en');
  String? value(CatalogueItem item, InfoFact fact) =>
      infoValue(strings, item, fact)?.value;

  group('facts', () {
    test('a placeholder release date gives no year or date', () {
      expect(yearOf('0101-01-01'), isNull);
      expect(yearOf('0001-01-01'), isNull);
      expect(yearOf('2021-04-06'), '2021');
      final item = _item(const CatalogueMetadata(releaseDate: '0101-01-01'));
      expect(value(item, InfoFact.year), isNull);
      expect(value(item, InfoFact.releaseDate), isNull);
    });

    test('values come from the server metadata', () {
      final item = _item(
        const CatalogueMetadata(
          authors: [
            CatalogueAuthor('Writer', 'writer'),
            CatalogueAuthor('Artist One', 'penciller'),
            CatalogueAuthor('Artist Two', 'Penciller'),
          ],
          publisher: 'Fixture Press',
          releaseDate: '2021-04-06',
          language: 'fr',
          ageRating: 16,
          status: 'ENDED',
          isbn: '9780000000002',
          tags: ['one', 'two'],
          readingDirection: 'RIGHT_TO_LEFT',
        ),
        itemCount: 20,
        pageCount: 192,
      );
      expect(value(item, InfoFact.writer), 'Writer');
      expect(value(item, InfoFact.penciller), 'Artist One, Artist Two');
      expect(value(item, InfoFact.publisher), 'Fixture Press');
      expect(value(item, InfoFact.year), '2021');
      expect(value(item, InfoFact.releaseDate), '2021-04-06');
      expect(value(item, InfoFact.language), 'Français');
      expect(value(item, InfoFact.ageRating), '16+');
      expect(value(item, InfoFact.status), 'Ended');
      expect(value(item, InfoFact.bookCount), '20 books');
      expect(value(item, InfoFact.pageCount), '192 pages');
      expect(value(item, InfoFact.isbn), '9780000000002');
      expect(value(item, InfoFact.tags), 'one, two');
      expect(value(item, InfoFact.direction), 'Right to left');
      expect(infoValue(strings, item, InfoFact.status)!.translated, isTrue);
      // Cells without text.
      expect(value(item, InfoFact.none), isNull);
      expect(value(item, InfoFact.websites), isNull);
    });

    test('what the server does not provide has no value', () {
      final item = _item(const CatalogueMetadata());
      for (final fact in InfoFact.values) {
        expect(value(item, fact), isNull, reason: fact.name);
      }
    });

    test('the artist is not repeated when it is the writer', () {
      const same = CatalogueMetadata(
        authors: [
          CatalogueAuthor('Yukinobu Tatsu', 'writer'),
          CatalogueAuthor('Yukinobu Tatsu', 'penciller'),
        ],
      );
      expect(artistsOf(same), isEmpty);
      expect(value(_item(same), InfoFact.penciller), isNull);
      expect(
        artistsOf(
          const CatalogueMetadata(authors: [CatalogueAuthor('A', 'writer')]),
        ),
        isEmpty,
      );
    });

    test('language names fall back to the upper-cased code', () {
      expect(languageOf('de-CH'), 'Deutsch');
      expect(languageOf('ja'), 'JA');
    });

    test('the byline falls back to every credit without a writer', () {
      expect(
        bylineNames(
          const CatalogueMetadata(
            authors: [
              CatalogueAuthor('Writer', 'writer'),
              CatalogueAuthor('Artist', 'penciller'),
            ],
          ),
        ),
        ['Writer'],
      );
      expect(
        bylineNames(
          const CatalogueMetadata(
            authors: [
              CatalogueAuthor('Artist', 'penciller'),
              CatalogueAuthor('Colorist', 'colorist'),
            ],
          ),
        ),
        ['Artist', 'Colorist'],
      );
    });
  });

  group('configuration', () {
    test('templates are at most two rows high', () {
      for (final template in InfoTemplate.values) {
        expect(template.rows.length, lessThanOrEqualTo(2));
        expect(template.cells, template.rows.fold(0, (a, b) => a + b));
      }
    });

    test('facts offered depend on the page', () {
      final series = InfoFact.forKind(CatalogueKind.series);
      final book = InfoFact.forKind(CatalogueKind.book);
      expect(series.first, InfoFact.none);
      expect(series, contains(InfoFact.bookCount));
      expect(series, isNot(contains(InfoFact.isbn)));
      expect(book, contains(InfoFact.isbn));
      expect(book, contains(InfoFact.pageCount));
      expect(book, isNot(contains(InfoFact.bookCount)));
    });

    test('defaults put the websites last', () {
      expect(InfoCardConfig.series.facts, [
        InfoFact.penciller,
        InfoFact.publisher,
        InfoFact.websites,
      ]);
      expect(InfoCardConfig.book.facts, [
        InfoFact.publisher,
        InfoFact.year,
        InfoFact.websites,
      ]);
      expect(
        InfoCardConfig.defaultFor(CatalogueKind.book),
        InfoCardConfig.book,
      );
    });

    test('changing the template keeps the cells in order', () {
      final grid = InfoCardConfig.series.withTemplate(InfoTemplate.grid);
      expect(grid.facts, [
        InfoFact.penciller,
        InfoFact.publisher,
        InfoFact.websites,
        InfoFact.none,
      ]);
      final wide = grid.withTemplate(InfoTemplate.wide);
      expect(wide.facts, [InfoFact.penciller]);
      expect(wide.withFact(0, InfoFact.year).facts.single, InfoFact.year);
    });

    test('round-trips through JSON and survives bad data', () {
      final config = InfoCardConfig(InfoTemplate.stack, const [
        InfoFact.language,
        InfoFact.tags,
      ]);
      expect(
        InfoCardConfig.fromJson(config.toJson(), InfoCardConfig.book),
        config,
      );
      for (final bad in [
        null,
        'x',
        <String, Object?>{'template': 'nope', 'facts': <Object?>[]},
        <String, Object?>{'template': 'grid'},
      ]) {
        expect(
          InfoCardConfig.fromJson(bad, InfoCardConfig.book),
          InfoCardConfig.book,
        );
      }
      // The genre switch is saved, and absent in older saves (shown).
      final noGenres = config.withGenres(false);
      expect(
        InfoCardConfig.fromJson(noGenres.toJson(), InfoCardConfig.book).genres,
        isFalse,
      );
      expect(
        InfoCardConfig.fromJson({
          'template': 'pair',
          'facts': ['publisher', 'year'],
        }, InfoCardConfig.book).genres,
        isTrue,
      );
      expect(noGenres.withTemplate(InfoTemplate.hidden).genres, isFalse);
      expect(InfoCardConfig(InfoTemplate.hidden, const []).facts, isEmpty);
      // Unknown facts become empty cells; extra facts are dropped.
      final loose = InfoCardConfig.fromJson({
        'template': 'pair',
        'facts': ['publisher', 'unknown', 'year'],
      }, InfoCardConfig.book);
      expect(loose.facts, [InfoFact.publisher, InfoFact.none]);
    });

    test('is saved with the UI preferences', () {
      final saved = UiPreferences(
        seriesInfoCard: InfoCardConfig(InfoTemplate.wide, const [
          InfoFact.bookCount,
        ]),
      );
      final restored = UiPreferences.fromJson(saved.toJson());
      expect(restored.seriesInfoCard, saved.seriesInfoCard);
      expect(restored.bookInfoCard, InfoCardConfig.book);
      expect(UiPreferences.fromJson({}).seriesInfoCard, InfoCardConfig.series);
    });
  });

  group('card layout', () {
    Future<void> pump(
      WidgetTester tester,
      CatalogueItem item,
      InfoCardConfig config, {
      double width = 390,
    }) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          child: localizedApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: InfoCard(item: item, config: config),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    const metadata = CatalogueMetadata(
      publisher: 'Fixture Press',
      language: 'fr',
      releaseDate: '2021-04-06',
    );

    testWidgets('two cells share a row, side by side', (tester) async {
      await pump(
        tester,
        _item(metadata),
        InfoCardConfig(InfoTemplate.pair, const [
          InfoFact.publisher,
          InfoFact.year,
        ]),
      );
      final publisher = tester.getTopLeft(find.text('Fixture Press'));
      final year = tester.getTopLeft(find.text('2021'));
      expect(publisher.dy, year.dy);
      expect(publisher.dx, lessThan(year.dx));
    });

    testWidgets('a cell without a value gives its row to its neighbour', (
      tester,
    ) async {
      await pump(
        tester,
        _item(metadata),
        InfoCardConfig(InfoTemplate.pair, const [
          InfoFact.isbn,
          InfoFact.publisher,
        ]),
      );
      expect(find.byType(VerticalDivider), findsNothing);
      // The remaining fact starts at the left edge of the card.
      expect(
        tester.getTopLeft(find.byIcon(infoFactIcon(InfoFact.publisher))).dx,
        lessThan(60),
      );
    });

    testWidgets('a row without any value disappears, and an empty card too', (
      tester,
    ) async {
      await pump(
        tester,
        _item(metadata),
        InfoCardConfig(InfoTemplate.stack, const [
          InfoFact.isbn,
          InfoFact.language,
        ]),
      );
      expect(find.byType(Divider), findsNothing);
      expect(find.text('Français'), findsOneWidget);
      await pump(
        tester,
        _item(const CatalogueMetadata()),
        InfoCardConfig(InfoTemplate.grid, const [
          InfoFact.publisher,
          InfoFact.year,
          InfoFact.websites,
        ]),
      );
      expect(find.byType(DecoratedBox), findsNothing);
    });

    testWidgets('many websites stay on one line that scrolls sideways', (
      tester,
    ) async {
      final links = [
        for (var i = 0; i < 12; i++)
          CatalogueLink('Site $i', 'https://anilist.co/$i'),
      ];
      await pump(
        tester,
        _item(CatalogueMetadata(links: links)),
        InfoCardConfig(InfoTemplate.wide, const [InfoFact.websites]),
      );
      final first = find.byKey(
        const ValueKey('catalogue-link-https://anilist.co/0'),
      );
      final last = find.byKey(
        const ValueKey('catalogue-link-https://anilist.co/11'),
      );
      // One line: the card is as high as one logo, not several rows of them.
      expect(tester.getSize(find.byType(InfoCard)).height, lessThan(100));
      expect(tester.getTopLeft(last).dx, greaterThan(400));
      await tester.drag(
        find.byType(SingleChildScrollView).last,
        const Offset(-1200, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(last).dx, lessThan(400));
      expect(tester.getTopLeft(first).dx, lessThan(0));
    });

    testWidgets('the hidden template shows no card', (tester) async {
      await pump(
        tester,
        _item(metadata),
        InfoCardConfig(InfoTemplate.hidden, const [InfoFact.publisher]),
      );
      expect(find.byType(DecoratedBox), findsNothing);
      expect(find.text('Fixture Press'), findsNothing);
    });

    testWidgets('a narrow card stacks its cells', (tester) async {
      await pump(
        tester,
        _item(metadata),
        InfoCardConfig(InfoTemplate.pair, const [
          InfoFact.publisher,
          InfoFact.year,
        ]),
        width: 280,
      );
      expect(find.byType(VerticalDivider), findsNothing);
      expect(
        tester.getTopLeft(find.text('2021')).dy,
        greaterThan(tester.getTopLeft(find.text('Fixture Press')).dy),
      );
    });
  });
}
