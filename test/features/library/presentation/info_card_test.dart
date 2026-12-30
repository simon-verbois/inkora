import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_metadata.dart';
import 'package:inkora/features/library/domain/info_card.dart';
import 'package:inkora/features/library/presentation/info_card.dart';
import 'package:inkora/features/library/presentation/series_about.dart';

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
      // Websites are logos, not text.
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
}
