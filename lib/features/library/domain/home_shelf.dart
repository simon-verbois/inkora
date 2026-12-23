import 'catalogue.dart';

/// A Home section, in display order. The first two come from the reading
/// shelf; the others are Komga's dashboard lists, one fetch each.
enum HomeShelf {
  keepReading('Keep reading'),
  onDeck('On deck'),
  releasedBooks('Recently released books'),
  addedBooks('Recently added books'),
  addedSeries('Recently added series'),
  updatedSeries('Recently updated series'),
  readBooks('Recently read books');

  const HomeShelf(this.label);

  /// Source message: the chip and the section title.
  final String label;

  /// Whether the shelf is a server list cached by the Home shelf repository
  /// (the reading shelves have their own, progress-aware repository).
  bool get isServerList => index >= releasedBooks.index;

  /// What the shelf lists.
  CatalogueKind get kind => this == addedSeries || this == updatedSeries
      ? CatalogueKind.series
      : CatalogueKind.book;

  static const serverLists = [
    releasedBooks,
    addedBooks,
    addedSeries,
    updatedSeries,
    readBooks,
  ];
}
