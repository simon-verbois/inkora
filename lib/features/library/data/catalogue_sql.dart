/// Pure SQL fragment builders of the catalogue store: no database access,
/// no state. Aliases name the `catalogue_entries` row being projected.
library;

import '../domain/catalogue_filters.dart';

/// SQL projection stays inside the published account/generation. A series
/// containing only documents is replaced by its individual ebook books;
/// mixed series retain their raster grouping alongside those ebooks.
String readingUnitsPredicate(String alias) =>
    """
  (($alias.kind = 'book' AND ${ebookPredicate(alias)}) OR
   ($alias.kind = 'series' AND (NOT EXISTS (
     SELECT 1 FROM catalogue_entries child
     WHERE child.account_id=$alias.account_id AND child.generation=$alias.generation
       AND child.kind='book' AND child.series_id=$alias.remote_id
       AND ${ebookPredicate('child')}) OR EXISTS (
     SELECT 1 FROM catalogue_entries child
     WHERE child.account_id=$alias.account_id AND child.generation=$alias.generation
       AND child.kind='book' AND child.series_id=$alias.remote_id
       AND NOT ${ebookPredicate('child')}))))
""";

String ebookPredicate(String alias) =>
    "COALESCE(json_extract($alias.descriptive_metadata, '\$.mediaType'), '') IN ('application/epub+zip', 'application/pdf')";

/// Latest explicit local intent wins; then acknowledged state and server shelf.
/// Correlated lookups use account/book primary keys, before count/pagination;
/// the server shelf is the derived `resume_shelf_books` table, never a scan of
/// the snapshot payload per catalogue row.
String readingState(
  String alias, {
  String id = 'remote_id',
  String? metadata,
}) =>
    """COALESCE(
  (SELECT CASE WHEN v.operation='markUnread' THEN 'unread' WHEN v.operation='complete' OR (v.document_locator IS NOT NULL AND json_extract(v.document_locator, '\$.locations.totalProgression')>=0.99) OR (v.document_locator IS NULL AND v.page_index>=v.page_count-1) THEN 'completed' ELSE 'inProgress' END
    FROM progress_events v WHERE v.account_id=$alias.account_id AND v.book_id=$alias.$id ORDER BY v.sequence DESC LIMIT 1),
  (SELECT CASE WHEN json_extract(h.baseline, '\$.completed')=1 THEN 'completed' WHEN json_extract(h.baseline, '\$.page') IS NOT NULL THEN 'inProgress' ELSE 'unread' END
    FROM progress_heads h WHERE h.account_id=$alias.account_id AND h.book_id=$alias.$id AND h.baseline IS NOT NULL),
  (SELECT 'inProgress' FROM reader_positions p WHERE p.account_id=$alias.account_id AND p.book_id=$alias.$id),
  (SELECT 'inProgress' FROM resume_shelf_books r WHERE r.account_id=$alias.account_id AND r.book_id=$alias.$id), json_extract(${metadata ?? '$alias.descriptive_metadata'}, '\$.readingStatus'), 'unread')""";

String seriesReadingBooks(String parent) =>
    "b.account_id=$parent.account_id AND b.generation=$parent.generation AND b.kind='book' AND b.series_id=$parent.remote_id AND b.available=1 AND b.deleted=0 AND NOT ${ebookPredicate('b')}";

/// Match the catalogue filters using the existing indexed series membership.
/// Resolve only the rows returned by the page or item lookup.
String readingStateProjection() {
  final books = seriesReadingBooks('e');
  final state = readingState('b');
  return """CASE e.kind
    WHEN 'book' THEN ${readingState('e')}
    WHEN 'series' THEN CASE
      WHEN NOT EXISTS (SELECT 1 FROM catalogue_entries b WHERE $books)
        THEN json_extract(e.descriptive_metadata, '\$.readingStatus')
      WHEN NOT EXISTS (SELECT 1 FROM catalogue_entries b WHERE $books AND $state<>'unread')
        THEN 'unread'
      WHEN NOT EXISTS (SELECT 1 FROM catalogue_entries b WHERE $books AND $state<>'completed')
        THEN 'completed'
      ELSE 'inProgress'
    END END""";
}

/// Parent lookup uses the account/generation/kind/remote identity index.
/// JSON predicates run only in the selected published scope, on filter changes.
String facetValue(CatalogueFacet facet) {
  final path = '\$.${facet.name}';
  final own = "json_extract(e.descriptive_metadata, '$path')";
  final parent =
      "(SELECT json_extract(p.descriptive_metadata, '$path') FROM catalogue_entries p WHERE p.account_id=e.account_id AND p.generation=e.generation AND p.kind='series' AND p.remote_id=e.series_id)";
  return "COALESCE(NULLIF(NULLIF(CAST($own AS TEXT), ''), '[]'), $parent)";
}
