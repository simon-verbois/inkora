import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/icons/inkora_icons.dart';
import 'package:inkora/features/library/domain/catalogue_metadata.dart';
import 'package:inkora/features/library/presentation/genre_style.dart';
import 'package:inkora/features/library/presentation/series_about.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('key facts', () {
    String labels(CatalogueMetadata metadata) =>
        SeriesKeyFacts.from(metadata).map((fact) => fact.label).join(',');

    test('a series without metadata has no facts', () {
      expect(SeriesKeyFacts.from(const CatalogueMetadata()), isEmpty);
    });

    test('leads with the artist, then publisher, year and type', () {
      const metadata = CatalogueMetadata(
        authors: [
          CatalogueAuthor('Writer Name', 'writer'),
          CatalogueAuthor('Artist Name', 'penciller'),
        ],
        language: 'fr',
        publisher: 'Shueisha',
        releaseDate: '2021-04-06',
        readingDirection: 'RIGHT_TO_LEFT',
        mediaType: 'application/zip',
      );
      final facts = SeriesKeyFacts.from(metadata);
      expect(labels(metadata), 'Penciller,Publisher,Year,Type');
      expect(facts.map((fact) => fact.value), [
        'Artist Name',
        'Shueisha',
        '2021',
        'Manga',
      ]);
    });

    test(
      'the writer is not repeated: the artist, the same person, falls back',
      () {
        const same = CatalogueMetadata(
          authors: [
            CatalogueAuthor('Yukinobu Tatsu', 'writer'),
            CatalogueAuthor('Yukinobu Tatsu', 'penciller'),
          ],
          language: 'fr',
        );
        expect(SeriesKeyFacts.artistsOf(same), isEmpty);
        final facts = SeriesKeyFacts.from(same);
        expect(facts.map((fact) => fact.label), ['Language']);
        expect(facts.single.value, 'Français');
        // Without a penciller credit there is no artist either.
        expect(
          SeriesKeyFacts.artistsOf(
            const CatalogueMetadata(authors: [CatalogueAuthor('A', 'writer')]),
          ),
          isEmpty,
        );
      },
    );

    test('several artists are joined', () {
      const metadata = CatalogueMetadata(
        authors: [
          CatalogueAuthor('Writer', 'writer'),
          CatalogueAuthor('Artist One', 'penciller'),
          CatalogueAuthor('Artist Two', 'Penciller'),
        ],
      );
      expect(
        SeriesKeyFacts.from(metadata).single.value,
        'Artist One, Artist Two',
      );
    });

    test('the first fact falls back from language to age rating', () {
      expect(
        SeriesKeyFacts.from(
          const CatalogueMetadata(language: 'de-CH', ageRating: 16),
        ).single.value,
        'Deutsch',
      );
      final age = SeriesKeyFacts.from(const CatalogueMetadata(ageRating: 16));
      expect(age.single.label, 'Age rating');
      expect(age.single.value, '16+');
      // A language the app does not offer shows its upper-cased code.
      expect(SeriesKeyFacts.languageOf('ja'), 'JA');
    });

    test('leaves out what the server does not provide', () {
      expect(
        labels(const CatalogueMetadata(publisher: 'Shueisha')),
        'Publisher',
      );
      // No four-digit year in the date, no recognised reading direction.
      expect(
        labels(
          const CatalogueMetadata(
            releaseDate: 'soon',
            readingDirection: 'VERTICAL',
          ),
        ),
        isEmpty,
      );
    });

    test('a placeholder release date gives no year', () {
      expect(SeriesKeyFacts.yearOf('0101-01-01'), isNull);
      expect(SeriesKeyFacts.yearOf('0001-01-01'), isNull);
      expect(SeriesKeyFacts.yearOf('2021-04-06'), '2021');
      expect(
        labels(const CatalogueMetadata(releaseDate: '0101-01-01')),
        isEmpty,
      );
    });

    test('a book shows publisher, year and language', () {
      const metadata = CatalogueMetadata(
        authors: [CatalogueAuthor('Writer', 'writer')],
        publisher: 'Fixture Press',
        releaseDate: '2021-04-06',
        language: 'fr',
        mediaType: 'application/epub+zip',
        readingDirection: 'LEFT_TO_RIGHT',
        ageRating: 12,
      );
      final facts = SeriesKeyFacts.forBook(metadata);
      expect(facts.map((fact) => fact.label), [
        'Publisher',
        'Year',
        'Language',
      ]);
      expect(facts.map((fact) => fact.value), [
        'Fixture Press',
        '2021',
        'Français',
      ]);
      expect(SeriesKeyFacts.forBook(const CatalogueMetadata()), isEmpty);
      expect(
        SeriesKeyFacts.forBook(
          const CatalogueMetadata(releaseDate: '0101-01-01'),
        ),
        isEmpty,
      );
    });

    test('maps the reading direction to a type, except for ebooks', () {
      String? type(String direction, [String media = '']) =>
          SeriesKeyFacts.typeOf(
            CatalogueMetadata(readingDirection: direction, mediaType: media),
          );
      expect(type('LEFT_TO_RIGHT'), 'Comic');
      expect(type('right_to_left'), 'Manga');
      expect(type('WEBTOON'), 'Webtoon');
      expect(type('LEFT_TO_RIGHT', 'application/epub+zip'), isNull);
      expect(type('LEFT_TO_RIGHT', 'application/pdf'), isNull);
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

  group('genre style', () {
    test('known genres keep their icon in several languages', () {
      expect(genreStyle('Action').icon, InkIcons.lightning);
      expect(genreStyle('Comédie').icon, InkIcons.smiley);
      expect(genreStyle('Comedy').icon, InkIcons.smiley);
      expect(genreStyle('Surnaturel').icon, InkIcons.ghost);
      expect(genreStyle('Romance').icon, InkIcons.heart);
      expect(genreStyle('Slice of Life').icon, InkIcons.sun);
      expect(genreStyle('Science-Fiction').icon, InkIcons.rocket);
    });

    test('an unknown genre gets the tag icon and a stable hue', () {
      final first = genreStyle('Gastronomy');
      expect(first.icon, InkIcons.tag);
      expect(genreStyle('Gastronomy').hue, first.hue);
      expect(first.hue, inInclusiveRange(0, 359));
    });

    test('the foreground stays readable in both brightnesses', () {
      final style = genreStyle('Action');
      expect(
        style.foreground(Brightness.dark).computeLuminance(),
        greaterThan(style.foreground(Brightness.light).computeLuminance()),
      );
    });
  });
}
