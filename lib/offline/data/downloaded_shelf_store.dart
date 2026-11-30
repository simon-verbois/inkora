import 'dart:convert';

import 'package:drift/drift.dart';

import '../../features/library/data/catalogue_store.dart';
import '../../features/library/domain/catalogue.dart';
import '../../features/library/domain/catalogue_filters.dart';
import '../../features/library/domain/catalogue_metadata.dart';
import 'download_store.dart';

/// Committed download bytes of job `j`, through the reader_assets_book index.
const _jobBytes =
    "(SELECT COALESCE(SUM(a.byte_length), 0) FROM reader_assets a WHERE a.tier='download' AND a.account_id=j.account_id AND a.book_id=j.book_id AND a.revision=j.revision)";

/// One completed download: its job, catalogue item and committed bytes.
typedef DownloadedBook = ({DownloadJob job, CatalogueItem item, int bytes});
typedef DownloadedSeries = ({
  CatalogueItem item,
  CatalogueItem artwork,
  List<DownloadedBook> books,
});

/// The completed-download shelf of a [DownloadStore] account: catalogue
/// joins and grouping for the Downloads page and cover badges. An extension,
/// so existing `store.completedSeries()` call sites keep working.
extension DownloadedShelfStore on DownloadStore {
  /// One published, account-scoped snapshot; covers reuse catalogue cache keys.
  /// Saved manifests still identify books removed from the remote catalogue.
  /// Catalogue identities (`book:ID`, `series:ID`) with at least one
  /// completed download. Reads two columns through SQL (no manifest decode)
  /// and emits only when the set changes, so job progress writes do not
  /// rebuild cover badges.
  Stream<Set<String>> completedIdentities() => database
      .customSelect(
        """SELECT DISTINCT j.book_id AS book_id, json_extract(j.manifest, '\$.seriesId') AS series_id
        FROM download_jobs j WHERE j.account_id=? AND j.state='complete'""",
        variables: [Variable(accountId)],
        readsFrom: {database.downloadJobs},
      )
      .watch()
      .map(
        (rows) => {
          for (final row in rows) ...[
            'book:${row.read<String>('book_id')}',
            if (row.readNullable<String>('series_id') case final String id
                when id.isNotEmpty)
              'series:$id',
          ],
        },
      )
      .distinct((a, b) => a.length == b.length && a.containsAll(b));

  Stream<List<DownloadedBook>> completedBooks() => database
      .customSelect(
        '''SELECT j.*, e.modified AS cover_modified, e.descriptive_metadata AS book_metadata,
          $_jobBytes AS download_bytes
        FROM download_jobs j
        LEFT JOIN catalogue_snapshots s ON s.account_id=j.account_id
        LEFT JOIN catalogue_entries e ON e.account_id=j.account_id
          AND e.generation=s.generation AND e.kind='book' AND e.remote_id=j.book_id
        WHERE j.account_id=? AND j.state='complete' ORDER BY j.rowid''',
        variables: [Variable(accountId)],
        readsFrom: {database.downloadJobs, database.catalogueSnapshots},
      )
      .watch()
      .map((rows) => [for (final row in rows) _downloadedBook(row)]);

  DownloadedBook _downloadedBook(QueryRow row) {
    final job = DownloadJob(row);
    final manifest = job.manifest;
    final fields = jsonDecode(
      row.readNullable<String>('book_metadata') ?? '{}',
    ) as Map<String, dynamic>;
    final parent = jsonDecode(
      row.readNullable<String>('series_metadata') ?? '{}',
    ) as Map<String, dynamic>;
    // Match the catalogue's effective facet values when book fields are absent.
    for (final facet in CatalogueFacet.values) {
      final value = fields[facet.name];
      if (value == null || value == '' || value is List && value.isEmpty) {
        fields[facet.name] = parent[facet.name];
      }
    }
    final item = CatalogueItem(
      kind: CatalogueKind.book,
      id: manifest.bookId,
      title: manifest.title,
      readingStatus:
          ReadingStatus.values
              .where((v) => v.name == row.readNullable<String>('reading_state'))
              .firstOrNull ??
          ReadingStatus.unread,
      metadata: CatalogueMetadata.fromJson({
        ...fields,
        'mediaType': manifest.documentType ?? fields['mediaType'] ?? '',
      }),
      libraryId: manifest.libraryId,
      seriesId: manifest.seriesId,
      pageCount: manifest.pages.length,
      number: row.data['book_number'] is num
          ? (row.data['book_number'] as num).toDouble()
          : 0,
      modified:
          row.readNullable<int>('cover_modified') ?? manifest.revision.hashCode,
    );
    return (
      job: job,
      item: item,
      bytes: row.readNullable<int>('download_bytes') ?? 0,
    );
  }

  /// Group completed volumes using only the account's published generation.
  /// Manifests retain access when series metadata has disappeared.
  Stream<List<DownloadedSeries>> completedSeries({
    bool includeReadingStatus = false,
  }) => database
      .customSelect(
        '''SELECT j.*, ${includeReadingStatus ? CatalogueStore.readingState('j', id: 'book_id', metadata: 'b.descriptive_metadata') : 'NULL'} AS reading_state, b.modified AS cover_modified,
      COALESCE(b.series_id, json_extract(j.manifest, '\$.seriesId')) AS parent_id,
      b.number AS book_number, b.descriptive_metadata AS book_metadata, p.descriptive_metadata AS series_metadata, p.title AS series_title,
      p.modified AS series_modified, p.library_id AS series_library,
      $_jobBytes AS download_bytes
    FROM download_jobs j
    LEFT JOIN catalogue_snapshots s ON s.account_id=j.account_id
    LEFT JOIN catalogue_entries b ON b.account_id=j.account_id
      AND b.generation=s.generation AND b.kind='book' AND b.remote_id=j.book_id
    LEFT JOIN catalogue_entries p ON p.account_id=j.account_id
      AND p.generation=s.generation AND p.kind='series'
      AND p.remote_id=COALESCE(b.series_id, json_extract(j.manifest, '\$.seriesId'))
    WHERE j.account_id=? AND j.state='complete'
    ORDER BY COALESCE(b.number, 0), j.rowid''',
        variables: [Variable(accountId)],
        readsFrom: {
          database.downloadJobs,
          database.catalogueSnapshots,
          if (includeReadingStatus) ...{
            database.bookReadingStates,
            database.resumeSnapshots,
          },
        },
      )
      .watch()
      .map((rows) {
        final groups = <String, List<DownloadedBook>>{};
        final metadata = <String, QueryRow>{};
        for (final row in rows) {
          final book = _downloadedBook(row);
          final parent = row.readNullable<String>('parent_id');
          final key = book.item.isEbook
              ? book.item.identity
              : 'series:${parent ?? 'unassigned'}';
          groups.putIfAbsent(key, () => []).add(book);
          metadata[key] = row;
        }
        return [
          for (final group in groups.entries)
            _downloadedSeries(metadata[group.key]!, group.value),
        ];
      });

  DownloadedSeries _downloadedSeries(
    QueryRow first,
    List<DownloadedBook> saved,
  ) {
    final id = first.readNullable<String>('parent_id');
    // Several revisions of one book must not create several volume cards.
    final books = <String, DownloadedBook>{};
    for (final book in saved) {
      books[book.item.id] = book;
    }
    if (saved.first.item.isEbook) {
      return (
        item: saved.last.item,
        artwork: saved.last.item,
        books: List.unmodifiable(books.values),
      );
    }
    final title = first.readNullable<String>('series_title');
    final item = CatalogueItem(
      kind: CatalogueKind.series,
      id: id ?? 'unassigned',
      title: title ?? (id == null ? 'Unassigned series' : 'Saved series'),
      readingStatus:
          books.values.every(
            (b) => b.item.readingStatus == ReadingStatus.completed,
          )
          ? ReadingStatus.completed
          : books.values.every(
              (b) => b.item.readingStatus == ReadingStatus.unread,
            )
          ? ReadingStatus.unread
          : ReadingStatus.inProgress,
      libraryId: first.readNullable<String>('series_library'),
      metadata: CatalogueMetadata.fromJson(
        jsonDecode(first.readNullable<String>('series_metadata') ?? '{}')
            as Map<String, dynamic>,
      ),
      itemCount: books.length,
      modified: first.readNullable<int>('series_modified') ?? 0,
    );
    return (
      item: item,
      artwork: title == null ? books.values.first.item : item,
      books: List.unmodifiable(books.values),
    );
  }
}
