import 'catalogue.dart';

final class ResumeEntry {
  const ResumeEntry({
    required this.item,
    required this.pageIndex,
    required this.pageCount,
    required this.fraction,
    this.seriesTitle = 'Unknown series',
    this.onDeck = false,
    this.raster = true,
    this.pageKnown = true,
    this.totalProgression,
  });
  final CatalogueItem item;
  final String seriesTitle;
  final int pageIndex, pageCount;
  final double fraction;
  final double? totalProgression;
  final bool raster, pageKnown, onDeck;
  bool get isEbook => item.isEbook || !raster;
  String get readingIdentity => isEbook || item.seriesId == null
      ? item.identity
      : 'series:${item.seriesId}';
  double get progress => onDeck
      ? 0
      : totalProgression ??
            (pageCount < 1
                ? 0
                : ((pageIndex + fraction) / pageCount).clamp(0, 1));

  /// Value equality, so `select`/`distinct` consumers skip re-read entries
  /// that did not change. The book is compared by identity, server version
  /// (`modified`, which also keys its cover) and the fields shelves show.
  @override
  bool operator ==(Object other) =>
      other is ResumeEntry &&
      other.seriesTitle == seriesTitle &&
      other.pageIndex == pageIndex &&
      other.pageCount == pageCount &&
      other.fraction == fraction &&
      other.totalProgression == totalProgression &&
      other.raster == raster &&
      other.pageKnown == pageKnown &&
      other.onDeck == onDeck &&
      _sameBook(other.item, item);

  @override
  int get hashCode => Object.hash(
    item.kind,
    item.id,
    item.modified,
    seriesTitle,
    pageIndex,
    pageCount,
    fraction,
    totalProgression,
    onDeck,
  );

  static bool _sameBook(CatalogueItem a, CatalogueItem b) =>
      identical(a, b) ||
      (a.kind == b.kind &&
          a.id == b.id &&
          a.modified == b.modified &&
          a.title == b.title &&
          a.number == b.number &&
          a.pageCount == b.pageCount &&
          a.seriesId == b.seriesId &&
          a.libraryId == b.libraryId &&
          a.readingStatus == b.readingStatus &&
          a.readPage == b.readPage &&
          a.readModified == b.readModified &&
          a.available == b.available &&
          a.deleted == b.deleted &&
          a.membershipRemoved == b.membershipRemoved &&
          a.metadata.mediaType == b.metadata.mediaType);
}
