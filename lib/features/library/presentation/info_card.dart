import '../../../app/l10n/app_strings.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_metadata.dart';
import '../domain/info_card.dart';
import 'catalogue_detail_widgets.dart' show humanizeMetadata;
import 'series_about.dart' show bylineNames;
import 'series_header.dart' show seriesStatusLabel;

/// One resolved fact: label source key and value. A [translated] value
/// is a source key; any other is server text.
typedef InfoValue = ({String label, String value, bool translated});

final _year = RegExp(r'(?:^|\D)(\d{4})(?:\D|$)');

/// The four-digit year of a release date, or null when there is none or it is
/// a placeholder such as `0101-01-01`.
String? yearOf(String releaseDate) {
  final year = _year.firstMatch(releaseDate)?.group(1);
  return year != null && int.parse(year) >= 1000 ? year : null;
}

/// The artists (pencillers) when they differ from the writers shown in the
/// byline.
List<String> artistsOf(CatalogueMetadata metadata) {
  final artists = metadata.authors
      .where((author) => author.role.toLowerCase() == 'penciller')
      .map((author) => author.name)
      .toSet();
  final writers = bylineNames(metadata).toSet();
  return artists.isEmpty ||
          (artists.length == writers.length && artists.containsAll(writers))
      ? const []
      : artists.toList();
}

/// Name of a language from its code: the app's own name when it is one of the
/// supported languages, the upper-cased code otherwise.
String languageOf(String code) {
  final primary = code.toLowerCase().split(RegExp(r'[-_]')).first;
  return languageNames[primary] ?? primary.toUpperCase();
}

/// Source message naming [fact] in lists and cells.
String infoFactLabel(InfoFact fact) => switch (fact) {
  InfoFact.writer => 'Writer',
  InfoFact.penciller => 'Penciller',
  InfoFact.publisher => 'Publisher',
  InfoFact.year => 'Year',
  InfoFact.releaseDate => 'Release date',
  InfoFact.language => 'Language',
  InfoFact.ageRating => 'Age rating',
  InfoFact.status => 'Publication status',
  InfoFact.bookCount => 'Books',
  InfoFact.pageCount => 'Pages',
  InfoFact.isbn => 'ISBN',
  InfoFact.direction => 'Direction',
  InfoFact.tags => 'Tags',
  InfoFact.websites => 'Websites',
};

/// The value of [fact] for [item], or null when the server has none (or the
/// fact is [InfoFact.websites], which has no text).
InfoValue? infoValue(AppStrings strings, CatalogueItem item, InfoFact fact) {
  final metadata = item.metadata;
  InfoValue? text(String value, {bool translated = false}) => value.isEmpty
      ? null
      : (label: infoFactLabel(fact), value: value, translated: translated);
  return switch (fact) {
    InfoFact.websites => null,
    InfoFact.writer => text(
      metadata.authors
          .where((author) => author.role.toLowerCase() == 'writer')
          .map((author) => author.name)
          .toSet()
          .join(', '),
    ),
    InfoFact.penciller => text(artistsOf(metadata).join(', ')),
    InfoFact.publisher => text(metadata.publisher),
    InfoFact.year => text(yearOf(metadata.releaseDate) ?? ''),
    InfoFact.releaseDate => text(
      yearOf(metadata.releaseDate) == null ? '' : metadata.releaseDate.trim(),
    ),
    InfoFact.language => text(
      metadata.language.isEmpty ? '' : languageOf(metadata.language),
    ),
    InfoFact.ageRating => text(
      metadata.ageRating == null ? '' : '${metadata.ageRating}+',
    ),
    InfoFact.status => text(
      metadata.status.isEmpty ? '' : seriesStatusLabel(metadata.status),
      translated: true,
    ),
    InfoFact.bookCount => text(
      item.itemCount > 0 ? strings.quantity(item.itemCount, 'book') : '',
    ),
    InfoFact.pageCount => text(
      item.pageCount > 0 ? strings.quantity(item.pageCount, 'page') : '',
    ),
    InfoFact.isbn => text(metadata.isbn),
    InfoFact.direction => text(
      metadata.readingDirection.isEmpty
          ? ''
          : humanizeMetadata(metadata.readingDirection),
      translated: true,
    ),
    InfoFact.tags => text(metadata.tags.join(', ')),
  };
}
