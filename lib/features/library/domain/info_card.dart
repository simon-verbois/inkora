import 'catalogue.dart';

/// A fact of a book's publication details.
enum InfoFact {
  writer,
  penciller,
  publisher,
  year,
  releaseDate,
  language,
  ageRating,
  status,
  bookCount,
  pageCount,
  isbn,
  direction,
  tags,
  websites;

  /// The facts a page of [kind] offers.
  static List<InfoFact> forKind(CatalogueKind kind) => [
    for (final fact in values)
      if (!(kind == CatalogueKind.book && fact == bookCount) &&
          !(kind != CatalogueKind.book &&
              (fact == pageCount || fact == isbn || fact == releaseDate)))
        fact,
  ];
}
