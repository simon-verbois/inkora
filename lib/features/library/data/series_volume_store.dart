part of 'catalogue_store.dart';

/// Lean volume rows and device progress of one series.
extension CatalogueSeriesVolumes on CatalogueStore {
  /// Lean, ordered volume rows of one series. Re-read only when a catalogue
  /// generation or library selection is published; descriptive JSON fields
  /// are extracted by SQLite on the database isolate, never decoded here.
  /// Books gone from the server (deleted, or merged into other files) are
  /// left out; their rows stay in the snapshot for history.
  Stream<List<SeriesVolume>> watchSeriesVolumes(String seriesId) =>
      watchPublications().asyncMap((_) => readSeriesVolumes(seriesId));

  Future<List<SeriesVolume>> readSeriesVolumes(String seriesId) async {
    final rows = await database
        .customSelect(
          '''SELECT e.remote_id, e.title, e.library_id, e.number, e.page_count,
            e.modified, e.available, e.deleted,
            json_extract(e.descriptive_metadata, '\$.mediaType') AS media_type,
            json_extract(e.descriptive_metadata, '\$.readingStatus') AS server_status,
            json_extract(e.descriptive_metadata, '\$.readPage') AS server_page,
            json_extract(e.descriptive_metadata, '\$.readModified') AS server_modified
          FROM catalogue_snapshots s
          JOIN catalogue_entries e ON e.account_id=s.account_id AND e.generation=s.generation
          WHERE s.account_id=? AND e.kind='book' AND e.series_id=?
            AND e.available=1 AND e.deleted=0 AND ${_visible('e')}
          ORDER BY e.number, e.sort_title, e.remote_id''',
          variables: [Variable(accountId), Variable(seriesId)],
        )
        .get();
    return [
      for (final row in rows)
        SeriesVolume(
          id: row.read<String>('remote_id'),
          seriesId: seriesId,
          title: row.read<String>('title'),
          libraryId: row.readNullable<String>('library_id'),
          number: row.read<double>('number'),
          pageCount: row.read<int>('page_count'),
          modified: row.read<int>('modified'),
          available: row.read<bool>('available') && !row.read<bool>('deleted'),
          mediaType: row.readNullable<String>('media_type') ?? '',
          serverStatus:
              ReadingStatus.values
                  .where(
                    (v) => v.name == row.readNullable<String>('server_status'),
                  )
                  .firstOrNull ??
              ReadingStatus.unread,
          serverPage: row.readNullable<int>('server_page'),
          serverModified: row.readNullable<String>('server_modified'),
        ),
    ];
  }

  /// Device progress of one series' books (latest outbox intent, observed
  /// baseline, exact reader position). It wakes on local reading writes, but
  /// emits only when a book's effective inputs change; every lookup uses the
  /// progress tables' account/book primary keys.
  Stream<Map<String, LocalVolumeProgress>> watchSeriesLocalProgress(
    String seriesId,
  ) => database
      .customSelect(
        '''SELECT e.remote_id AS book_id, v.operation, v.page_index AS event_page,
          v.page_count AS event_count,
          json_extract(v.document_locator, '\$.locations.totalProgression') AS event_total,
          h.baseline IS NOT NULL AS has_baseline,
          COALESCE(json_extract(h.baseline, '\$.completed'), 0) AS baseline_completed,
          json_extract(h.baseline, '\$.page') AS baseline_page,
          p.page_index AS position_page,
          EXISTS (SELECT 1 FROM progress_events c WHERE c.account_id=e.account_id
            AND c.book_id=e.remote_id AND c.state='conflict') AS conflict
        FROM catalogue_snapshots s
        JOIN catalogue_entries e ON e.account_id=s.account_id AND e.generation=s.generation
        LEFT JOIN progress_events v ON v.account_id=e.account_id AND v.book_id=e.remote_id
          AND v.sequence=(SELECT MAX(x.sequence) FROM progress_events x
            WHERE x.account_id=e.account_id AND x.book_id=e.remote_id)
        LEFT JOIN progress_heads h ON h.account_id=e.account_id AND h.book_id=e.remote_id
        LEFT JOIN reader_positions p ON p.account_id=e.account_id AND p.book_id=e.remote_id
        WHERE s.account_id=? AND e.kind='book' AND e.series_id=?
          AND (v.book_id IS NOT NULL OR h.baseline IS NOT NULL OR p.book_id IS NOT NULL)''',
        variables: [Variable(accountId), Variable(seriesId)],
        readsFrom: {
          database.catalogueSnapshots,
          database.progressEvents,
          database.progressHeads,
          database.readerPositions,
        },
      )
      .watch()
      .map(
        (rows) => {
          for (final row in rows)
            row.read<String>('book_id'): LocalVolumeProgress(
              operation: row.readNullable<String>('operation'),
              eventPage: row.readNullable<int>('event_page'),
              eventPageCount: row.readNullable<int>('event_count'),
              eventTotal: row.readNullable<double>('event_total'),
              hasBaseline: row.read<bool>('has_baseline'),
              baselineCompleted: row.read<int>('baseline_completed') == 1,
              baselinePage: row.readNullable<int>('baseline_page'),
              positionPage: row.readNullable<int>('position_page'),
              conflict: row.read<bool>('conflict'),
            ),
        },
      )
      .distinct(CatalogueStore.sameProgress);
}
