part of 'catalogue_store.dart';

/// Local Continue reading positions and library visibility of resume entries.
extension CatalogueResume on CatalogueStore {
  Future<List<ResumeEntry>> visibleResume(List<ResumeEntry> entries) async {
    final visible = await libraryVisibility();
    return entries
        .where((entry) => visible(entry.item.libraryId))
        .toList(growable: false);
  }

  /// Whether a book of a library may be shown: not a revoked library and,
  /// with an explicit local selection, a selected one. Two small reads.
  Future<bool Function(String? libraryId)> libraryVisibility() async {
    if (!applyLibraryVisibility) return (_) => true;
    final selected = LibraryVisibilityStore.decode(await visibility.payload());
    final active = await snapshot();
    final denied = active == null
        ? <String>{}
        : (await database
                  .customSelect(
                    "SELECT remote_id FROM catalogue_entries WHERE account_id=? AND generation=? AND kind='library' AND (available=0 OR deleted=1)",
                    variables: [
                      Variable(accountId),
                      Variable(active.generation),
                    ],
                  )
                  .get())
              .map((row) => row.read<String>('remote_id'))
              .toSet();
    return (String? library) =>
        !denied.contains(library) &&
        (selected == null || selected.contains(library));
  }

  /// Up to 40 unfinished local positions, most recently opened first.
  Future<List<ResumeEntry>> readResume() async =>
      _resumeRows(await _resumeQuery().get());

  Future<Map<String, String>> resumeSeriesTitles(Set<String> ids) async {
    final active = await snapshot();
    if (active == null || ids.isEmpty) return {};
    final rows =
        await (database.select(database.catalogueEntries)..where(
              (row) =>
                  row.accountId.equals(accountId) &
                  row.generation.equals(active.generation) &
                  row.kind.equals('series') &
                  row.remoteId.isIn(ids),
            ))
            .get();
    return {for (final row in rows) row.remoteId: row.title};
  }

  /// Unfinished local positions with a matching raster/ebook manifest. The
  /// finished, pending-intent and completed-baseline exclusions run in SQL
  /// before the limit, so finished books never crowd unfinished ones out.
  /// Positions carry no timestamp; the book's last opening in the reading
  /// history orders by recency, then title for books without history.
  Selectable<QueryRow> _resumeQuery() => database.customSelect(
    '''SELECT r.* FROM (SELECT e.*, 0 AS membership_removed, p.page_index,
        p.fraction, p.revision AS position_revision,
        json_extract(m.payload, '\$.revision') AS manifest_revision,
        json_extract(m.payload, '\$.accountId') AS manifest_account,
        COALESCE(json_extract(m.payload, '\$.positionCount'), json_array_length(m.payload, '\$.pages')) AS manifest_pages,
        json_extract(m.payload, '\$.documentType') AS document_type,
        json_extract(p.document_locator, '\$.locations.totalProgression') AS ebook_total,
        series.title AS series_title,
        h.baseline, CASE WHEN json_valid(h.baseline)
          THEN json_extract(h.baseline, '\$.completed') END AS baseline_completed,
        (SELECT operation FROM progress_events v
          WHERE v.account_id=p.account_id AND v.book_id=p.book_id
          ORDER BY v.sequence DESC LIMIT 1) AS pending_operation,
        (SELECT rh.opened_at FROM reading_history rh
          WHERE rh.account_id=p.account_id AND rh.book_id=p.book_id) AS opened_at
      FROM reader_positions p
      JOIN catalogue_snapshots s ON s.account_id=p.account_id
      JOIN catalogue_entries e ON e.account_id=p.account_id AND e.generation=s.generation
        AND e.kind='book' AND e.remote_id=p.book_id
      JOIN reader_manifests m ON m.account_id=p.account_id AND m.book_id=p.book_id
      LEFT JOIN catalogue_entries series ON series.account_id=e.account_id
        AND series.generation=e.generation AND series.kind='series'
        AND series.remote_id=e.series_id
      LEFT JOIN progress_heads h ON h.account_id=p.account_id AND h.book_id=p.book_id
      WHERE p.account_id=? AND e.available=1 AND e.deleted=0 AND ${_visible('e')}) r
      WHERE r.manifest_revision=r.position_revision AND r.manifest_account=?
        AND r.manifest_pages>=1 AND r.page_index>=0
        AND NOT (CASE WHEN r.document_type='application/epub+zip'
          THEN COALESCE(r.ebook_total, 0)>=0.99
          ELSE r.page_index>=r.manifest_pages-1 END)
        AND COALESCE(r.pending_operation, '') NOT IN ('complete', 'markUnread')
        AND NOT (r.pending_operation IS NULL AND COALESCE(r.baseline_completed, 0)=1)
      ORDER BY r.opened_at IS NULL, r.opened_at DESC, r.sort_title, r.remote_id
      LIMIT 40''',
    variables: [Variable(accountId), Variable(accountId)],
    readsFrom: {
      database.catalogueSnapshots,
      database.readerPositions,
      database.readerManifests,
      database.progressEvents,
      database.progressHeads,
    },
  );

  List<ResumeEntry> _resumeRows(List<QueryRow> rows) {
    final result = <ResumeEntry>[];
    for (final row in rows) {
      try {
        // SQLite extracts manifest fields on the database isolate; the full
        // page array is never decoded on the UI isolate for Home.
        final revision = row.read<String>('position_revision');
        final page = row.read<int>('page_index');
        final count = row.readNullable<int>('manifest_pages') ?? 0;
        final operation = row.readNullable<String>('pending_operation');
        final epub =
            row.readNullable<String>('document_type') == 'application/epub+zip';
        final total = row.readNullable<double>('ebook_total');
        final baseline = row.readNullable<String>('baseline');
        if (row.readNullable<String>('manifest_revision') != revision ||
            row.readNullable<String>('manifest_account') != accountId ||
            count < 1 ||
            page < 0 ||
            (epub ? (total ?? 0) >= .99 : page >= count - 1) ||
            operation == 'complete' ||
            operation == 'markUnread') {
          continue;
        }
        if (operation == null &&
            baseline != null &&
            (jsonDecode(baseline) as Map<String, dynamic>)['completed'] ==
                true) {
          continue;
        }
        result.add(
          ResumeEntry(
            item: _item(row),
            seriesTitle:
                row.readNullable<String>('series_title') ?? 'Unknown series',
            pageIndex: page,
            pageCount: count,
            fraction: row.read<double>('fraction').clamp(0, 1),
            raster: !epub,
            totalProgression: total,
          ),
        );
      } catch (_) {
        /* Corrupt saved metadata cannot break the home hub. */
      }
    }
    return result;
  }
}
