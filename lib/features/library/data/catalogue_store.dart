import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/storage/app_database.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_filters.dart';
import '../domain/catalogue_metadata.dart';
import '../domain/resume_entry.dart';
import '../domain/volume_progress.dart';
import 'catalogue_sql.dart' as sql;
import 'library_visibility_store.dart';

part 'resume_store.dart';
part 'series_volume_store.dart';

final class CatalogueStore {
  CatalogueStore(
    this.database,
    this.accountId, {
    this.applyLibraryVisibility = true,
  });
  final bool applyLibraryVisibility;
  LibraryVisibilityStore get visibility =>
      LibraryVisibilityStore(database, accountId);
  String _visible(String alias) =>
      applyLibraryVisibility ? LibraryVisibilityStore.predicate(alias) : '1';
  final AppDatabase database;
  final String accountId;

  static String readingUnitsPredicate(String alias) =>
      sql.readingUnitsPredicate(alias);

  /// One upgrade refresh fills additive metadata fields in older snapshots
  /// (media type, reading status and the in-progress server page).
  Future<bool> needsMediaRefresh() async {
    final active = await snapshot();
    if (active == null) return false;
    final rows = await database
        .customSelect(
          "SELECT 1 FROM catalogue_entries WHERE account_id=? AND generation=? AND kind='book' AND available=1 AND (json_type(descriptive_metadata, '\$.mediaType') IS NULL OR json_type(descriptive_metadata, '\$.readingStatus') IS NULL OR (json_extract(descriptive_metadata, '\$.readingStatus')='inProgress' AND json_type(descriptive_metadata, '\$.readPage') IS NULL)) LIMIT 1",
          variables: [Variable(accountId), Variable(active.generation)],
        )
        .get();
    return rows.isNotEmpty;
  }

  /// The same fingerprint [CatalogueProbeSource] builds from the server, read
  /// from the active generation. Unavailable rows (kept for history) are left
  /// out so they never look like server items.
  Future<CatalogueProbe?> probe() async {
    final active = await snapshot();
    if (active == null) return null;
    final variables = [Variable(accountId), Variable(active.generation)];
    final kinds = await database.customSelect(
      """SELECT kind, COUNT(*) AS n, COALESCE(MAX(modified), 0) AS latest
          FROM catalogue_entries WHERE account_id=? AND generation=? AND available=1
          AND kind IN ('series','book','collection','readlist') GROUP BY kind""",
      variables: variables,
    ).get();
    final libraries = await database.customSelect(
      """SELECT remote_id, title FROM catalogue_entries
          WHERE account_id=? AND generation=? AND kind='library' AND available=1""",
      variables: variables,
    ).get();
    final progress = await database.customSelect(
      """SELECT json_extract(descriptive_metadata, '\$.readModified') AS read
          FROM catalogue_entries WHERE account_id=? AND generation=? AND kind='book'
          AND available=1 AND json_extract(descriptive_metadata, '\$.readingStatus')
          IN ('inProgress','completed')""",
      variables: variables,
    ).get();
    final signatures = {
      for (final row in kinds)
        CatalogueKind.values.byName(row.read<String>('kind')): KindSignature(
          row.read<int>('n'),
          row.read<int>('latest'),
        ),
    };
    return CatalogueProbe(
      libraries: [
        for (final row in libraries)
          '${row.read<String>('remote_id')}|${row.read<String>('title')}',
      ]..sort(),
      kinds: {
        for (final kind in const [
          CatalogueKind.series,
          CatalogueKind.book,
          CatalogueKind.collection,
          CatalogueKind.readlist,
        ])
          kind: signatures[kind] ?? const KindSignature(0, 0),
      },
      progress: KindSignature(
        progress.length,
        progress.fold<int>(
          0,
          (latest, row) =>
              readTimestamp(row.readNullable<String>('read')) > latest
              ? readTimestamp(row.readNullable<String>('read'))
              : latest,
        ),
      ),
    );
  }

  Future<CatalogueSnapshot?> snapshot() => (database.select(
    database.catalogueSnapshots,
  )..where((row) => row.accountId.equals(accountId))).getSingleOrNull();

  /// Emits when this account publishes a catalogue generation or changes its
  /// library selection (distinct values only).
  Stream<void> watchPublications() => database
      .customSelect(
        '''SELECT s.generation, s.updated_at,
      (SELECT payload FROM app_preferences WHERE key=?) AS visibility
      FROM (SELECT 1) seed LEFT JOIN catalogue_snapshots s ON s.account_id=?''',
        variables: [Variable(visibility.key), Variable(accountId)],
        readsFrom: {
          database.catalogueSnapshots,
          if (applyLibraryVisibility) database.appPreferences,
        },
      )
      .watchSingle()
      .map(
        (row) => (
          row.readNullable<String>('generation'),
          row.readNullable<String>('updated_at'),
          applyLibraryVisibility
              ? row.readNullable<String>('visibility')
              : null,
        ),
      )
      .distinct()
      .map((_) {});

  /// Merge narrowly observed publication/selection changes with reading writes.
  /// Other app preferences (including discovery's own writes) do not emit.
  Stream<void> watchReadingChanges({bool includeServerShelf = false}) =>
      Stream<void>.multi((controller) {
        final publications = watchPublications().listen(
          controller.add,
          onError: controller.addError,
        );
        final reading = watchTables(database, {
          if (includeServerShelf) database.resumeSnapshots,
          database.readerPositions,
          database.readerManifests,
          database.progressEvents,
          database.progressHeads,
        }).listen(controller.add, onError: controller.addError);
        controller.onCancel = () async {
          await publications.cancel();
          await reading.cancel();
        };
      });

  Stream<List<CatalogueItem>> watchAvailableLibraries() =>
      watchPublications().asyncMap(
        (_) => database
            .customSelect(
              '''SELECT e.*, 0 AS membership_removed FROM catalogue_entries e
      JOIN catalogue_snapshots s ON s.account_id=e.account_id AND s.generation=e.generation
      WHERE e.account_id=? AND e.kind='library' AND e.available=1 AND e.deleted=0
      ORDER BY e.sort_title, e.remote_id''',
              variables: [Variable(accountId)],
            )
            .get()
            .then((rows) => rows.map(_item).toList(growable: false)),
      );

  Future<void> discard(String generation) async {
    await database.transaction(() async {
      await (database.delete(database.catalogueEntries)..where(
            (row) =>
                row.accountId.equals(accountId) &
                row.generation.equals(generation),
          ))
          .go();
      await (database.delete(database.catalogueMemberships)..where(
            (row) =>
                row.accountId.equals(accountId) &
                row.generation.equals(generation),
          ))
          .go();
    });
  }

  Future<void> stage(String generation, List<CatalogueItem> items) =>
      database.transaction(() async {
        await database.batch((batch) {
          for (final item in items) {
            batch.insert(
              database.catalogueEntries,
              CatalogueEntriesCompanion.insert(
                accountId: accountId,
                generation: generation,
                kind: item.kind.name,
                remoteId: item.id,
                title: item.title,
                sortTitle: item.sortTitle.isEmpty
                    ? item.title.toLowerCase()
                    : item.sortTitle,
                summary: item.summary,
                searchText: item.searchText.isEmpty
                    ? item.title.toLowerCase()
                    : item.searchText,
                libraryId: Value(item.libraryId),
                seriesId: Value(item.seriesId),
                number: item.number,
                itemCount: item.itemCount,
                pageCount: item.pageCount,
                modified: item.modified,
                deleted: item.deleted,
                available: item.available,
                ordered: item.ordered,
                descriptiveMetadata: Value(
                  jsonEncode({
                    ...item.metadata.toJson(),
                    'readingStatus': item.readingStatus.name,
                    'readPage': ?item.readPage,
                    'readModified': ?item.readModified,
                  }),
                ),
              ),
            );
            for (var i = 0; i < item.members.length; i++) {
              batch.insert(
                database.catalogueMemberships,
                CatalogueMembershipsCompanion.insert(
                  accountId: accountId,
                  generation: generation,
                  groupKind: item.kind.name,
                  groupId: item.id,
                  itemKind: item.kind == CatalogueKind.collection
                      ? 'series'
                      : 'book',
                  itemId: item.members[i],
                  position: i,
                  removed: false,
                ),
              );
            }
          }
        });
      });

  /// Publish all kinds together, retaining unavailable rows and historical memberships.
  Future<void> publish(
    String generation,
    DateTime now,
    bool Function() canCommit,
  ) => database.transaction(() async {
    if (!canCommit()) throw StateError('Snapshot cancelled');
    final old = await snapshot();
    if (old != null) {
      await database.customStatement(
        '''
        INSERT INTO catalogue_entries
        SELECT o.account_id, ?, o.kind, o.remote_id, o.title, o.sort_title, o.summary,
          o.search_text, o.library_id, o.series_id, o.number, o.item_count, o.page_count,
          o.modified, o.deleted, 0, o.ordered, o.descriptive_metadata
        FROM catalogue_entries o
        WHERE o.account_id = ? AND o.generation = ? AND NOT EXISTS (
          SELECT 1 FROM catalogue_entries n WHERE n.account_id = o.account_id
          AND n.generation = ? AND n.kind = o.kind AND n.remote_id = o.remote_id)
      ''',
        [generation, accountId, old.generation, generation],
      );
      await database.customStatement(
        '''
        INSERT INTO catalogue_memberships
        SELECT o.account_id, ?, o.group_kind, o.group_id, o.item_kind, o.item_id, o.position, 1
        FROM catalogue_memberships o WHERE o.account_id = ? AND o.generation = ?
        AND NOT EXISTS (SELECT 1 FROM catalogue_memberships n WHERE n.account_id = o.account_id
          AND n.generation = ? AND n.group_kind = o.group_kind AND n.group_id = o.group_id
          AND n.item_id = o.item_id)
      ''',
        [generation, accountId, old.generation, generation],
      );
    }
    // Missing targets remain visible even if this client has never seen their metadata.
    await database.customStatement(
      '''
      INSERT OR IGNORE INTO catalogue_entries
      SELECT m.account_id, m.generation, m.item_kind, m.item_id,
        'Unavailable item', 'unavailable item', '', 'unavailable item', NULL, NULL,
        0, 0, 0, 0, 0, 0, 0, '{}'
      FROM catalogue_memberships m WHERE m.account_id = ? AND m.generation = ?
    ''',
      [accountId, generation],
    );
    if (!canCommit()) throw StateError('Snapshot cancelled');
    await database
        .into(database.catalogueSnapshots)
        .insertOnConflictUpdate(
          CatalogueSnapshotsCompanion.insert(
            accountId: accountId,
            generation: generation,
            updatedAt: now,
          ),
        );
    await (database.delete(database.catalogueEntries)..where(
          (row) =>
              row.accountId.equals(accountId) &
              row.generation.equals(generation).not(),
        ))
        .go();
    await (database.delete(database.catalogueMemberships)..where(
          (row) =>
              row.accountId.equals(accountId) &
              row.generation.equals(generation).not(),
        ))
        .go();
    if (!canCommit()) throw StateError('Snapshot cancelled');
  });

  Future<void> cleanAbandoned() => database.transaction(() async {
    final active = await snapshot();
    for (final table in ['catalogue_entries', 'catalogue_memberships']) {
      await database.customStatement(
        'DELETE FROM $table WHERE account_id = ? ${active == null ? '' : 'AND generation <> ?'}',
        [accountId, if (active != null) active.generation],
      );
    }
  });

  Stream<LocalCataloguePage> watch(CatalogueQuery query) =>
      _queryChanges(query).asyncMap((_) => read(query));

  /// Re-read the retained prefix after a publication or a state-classification
  /// change. [limit] keeps appended batches included.
  Stream<LocalCataloguePage> watchWindow(
    CatalogueQuery query,
    int Function() limit,
  ) => _queryChanges(query).asyncMap((_) => read(query, itemLimit: limit()));

  Stream<void> _queryChanges(CatalogueQuery query) {
    return _changesWithReadingState(
      reading: _showsReadingState(query.kind),
      downloads: query.filters.downloadedOnly,
    );
  }

  static bool _showsReadingState(CatalogueKind kind) =>
      kind == CatalogueKind.book || kind == CatalogueKind.series;

  Stream<void> _changesWithReadingState({
    required bool reading,
    bool downloads = false,
    bool favorites = false,
  }) {
    if (!reading && !downloads && !favorites) return watchPublications();
    return Stream<void>.multi((controller) {
      final publication = watchPublications().listen(
        controller.add,
        onError: controller.addError,
      );
      final state = database
          .tableUpdates(
            TableUpdateQuery.onAllTables([
              if (reading) ...[
                database.bookReadingStates,
                database.resumeSnapshots,
              ],
              if (downloads) database.readerDownloads,
              if (favorites) database.readingPreferences,
            ]),
          )
          .listen((_) => controller.add(null), onError: controller.addError);
      controller.onCancel = () async {
        await publication.cancel();
        await state.cancel();
      };
    });
  }

  static String readingState(
    String alias, {
    String id = 'remote_id',
    String? metadata,
  }) => sql.readingState(alias, id: id, metadata: metadata);

  Future<LocalCataloguePage> read(
    CatalogueQuery query, {
    int? itemLimit,
    int itemOffset = 0,
  }) => database.transaction(() async {
    if (query.page < 0 ||
        query.pageSize < 1 ||
        query.pageSize > 200 ||
        (itemLimit != null && itemLimit < 1) ||
        itemOffset < 0 ||
        (query.groupId == null) != (query.groupKind == null)) {
      throw ArgumentError('Invalid catalogue query');
    }
    if (query.readingUnits && query.kind != CatalogueKind.series) {
      throw ArgumentError(
        'Reading-unit queries require the series browse scope',
      );
    }
    final active = await snapshot();
    if (active == null) return const LocalCataloguePage([], 0, null);
    final (:join, :where, :args) = _scope(query, active.generation);
    final count = await database
        .customSelect(
          'SELECT COUNT(*) AS total FROM catalogue_entries e $join WHERE $where',
          variables: args,
        )
        .getSingle();
    final order = switch (query.sort) {
      CatalogueSort.title => 'e.sort_title ASC',
      CatalogueSort.titleDescending => 'e.sort_title DESC',
      CatalogueSort.recentlyUpdated => 'e.modified DESC',
      CatalogueSort.sequence =>
        query.groupId != null
            ? 'membership_removed ASC, membership_position ASC'
            : 'e.number ASC, e.sort_title ASC',
    };
    final ordering = '$order, e.remote_id ASC, e.kind ASC';
    final page =
        '''SELECT e.*,
          ${query.groupId == null ? '0' : 'm.removed'} AS membership_removed,
          ${query.groupId == null ? '0' : 'm.position'} AS membership_position
        FROM catalogue_entries e $join WHERE $where
        ORDER BY $ordering LIMIT ? OFFSET ?''';
    final rows = await database
        .customSelect(
          _showsReadingState(query.kind)
              ? '''WITH page AS MATERIALIZED ($page)
                SELECT e.*, ${sql.readingStateProjection()} AS effective_reading_status
                FROM page e ORDER BY $ordering'''
              : page,
          variables: [
            ...args,
            Variable(itemLimit ?? query.pageSize),
            Variable(
              itemLimit == null ? query.page * query.pageSize : itemOffset,
            ),
          ],
        )
        .get();
    return LocalCataloguePage(
      rows.map(_item).toList(growable: false),
      count.read<int>('total'),
      active.updatedAt,
    );
  });

  /// Result count of [query] for the filter sheet's "Show results" button:
  /// the same indexed scope and COUNT as [read], without loading any row.
  Future<int> count(CatalogueQuery query) => database.transaction(() async {
    if ((query.groupId == null) != (query.groupKind == null) ||
        (query.readingUnits && query.kind != CatalogueKind.series)) {
      throw ArgumentError('Invalid catalogue query');
    }
    final active = await snapshot();
    if (active == null) return 0;
    final (:join, :where, :args) = _scope(query, active.generation);
    final row = await database
        .customSelect(
          'SELECT COUNT(*) AS total FROM catalogue_entries e $join WHERE $where',
          variables: args,
        )
        .getSingle();
    return row.read<int>('total');
  });

  ({String join, String where, List<Variable<Object>> args}) _scope(
    CatalogueQuery query,
    String generation, {
    bool applyFilters = true,
  }) {
    final args = <Variable<Object>>[
      Variable(accountId),
      Variable(generation),
      if (!query.readingUnits) Variable(query.kind.name),
    ];
    var join = '';
    var where =
        "e.account_id = ? AND e.generation = ? AND ${query.readingUnits ? sql.readingUnitsPredicate('e') : 'e.kind = ?'} AND ${_visible('e')}";
    if (query.groupId != null) {
      final target = query.readingUnits
          ? "m.item_kind='series' AND m.item_id=CASE WHEN e.kind='book' THEN e.series_id ELSE e.remote_id END"
          : 'm.item_kind=e.kind AND m.item_id=e.remote_id';
      join =
          'JOIN catalogue_memberships m ON m.account_id=e.account_id AND m.generation=e.generation AND $target';
      where += ' AND m.group_kind = ? AND m.group_id = ?';
      args.addAll([Variable(query.groupKind!.name), Variable(query.groupId!)]);
    }
    if (query.libraryId != null) {
      where += ' AND e.library_id = ?';
      args.add(Variable(query.libraryId!));
    }
    if (query.seriesId != null) {
      where += ' AND e.series_id = ?';
      args.add(Variable(query.seriesId!));
    }
    if (!query.showUnavailable) {
      where += ' AND e.available = 1 AND e.deleted = 0';
      if (query.groupId != null) where += ' AND m.removed = 0';
    }
    // Bound variables and literal substring matching keep SQL/wildcard input harmless.
    for (final term
        in query.search
            .toLowerCase()
            .trim()
            .split(RegExp(r'\s+'))
            .where((term) => term.isNotEmpty)) {
      where += ' AND instr(e.search_text, ?) > 0';
      args.add(Variable(term));
    }
    if (applyFilters) {
      if (query.filters.readingStatus != ReadingStatus.any ||
          query.filters.downloadedOnly) {
        final child = sql.seriesReadingBooks('e');
        if (query.filters.readingStatus != ReadingStatus.any) {
          final status = query.filters.readingStatus;
          final book = sql.readingState('e');
          final state = sql.readingState('b');
          final series = switch (status) {
            ReadingStatus.unread =>
              "NOT EXISTS (SELECT 1 FROM catalogue_entries b WHERE $child AND $state<>'unread')",
            ReadingStatus.completed =>
              "EXISTS (SELECT 1 FROM catalogue_entries b WHERE $child) AND NOT EXISTS (SELECT 1 FROM catalogue_entries b WHERE $child AND $state<>'completed')",
            _ =>
              "EXISTS (SELECT 1 FROM catalogue_entries b WHERE $child AND $state<>'unread') AND EXISTS (SELECT 1 FROM catalogue_entries b WHERE $child AND $state<>'completed')",
          };
          where +=
              " AND ((e.kind='book' AND $book=?) OR (e.kind='series' AND ($series)))";
          args.add(Variable(status.name));
        }
        if (query.filters.downloadedOnly) {
          where +=
              " AND ((e.kind='book' AND EXISTS (SELECT 1 FROM reader_downloads d WHERE d.account_id=e.account_id AND d.book_id=e.remote_id)) OR (e.kind='series' AND EXISTS (SELECT 1 FROM catalogue_entries b JOIN reader_downloads d ON d.account_id=b.account_id AND d.book_id=b.remote_id WHERE $child)))";
        }
      }
      for (final entry in query.filters.values.entries) {
        final value = sql.facetValue(entry.key);
        if (entry.key == CatalogueFacet.mediaType) {
          where +=
              " AND ((e.kind<>'series' AND CAST($value AS TEXT)=?) OR (e.kind='series' AND EXISTS (SELECT 1 FROM catalogue_entries format_book WHERE format_book.account_id=e.account_id AND format_book.generation=e.generation AND format_book.kind='book' AND format_book.series_id=e.remote_id AND json_extract(format_book.descriptive_metadata, '\$.mediaType')=?)))";
          args.addAll([Variable(entry.value), Variable(entry.value)]);
          continue;
        }
        where += entry.key.multiple
            ? " AND EXISTS (SELECT 1 FROM json_each($value) f WHERE ${entry.key == CatalogueFacet.authors ? "json_extract(f.value, '\$.name')" : 'f.value'} = ?)"
            : ' AND CAST($value AS TEXT) = ?';
        args.add(Variable(entry.value));
      }
    }
    return (join: join, where: where, args: args);
  }

  /// One SQL aggregation per dimension, only while opening the filter sheet.
  /// No full catalogue objects or growing page prefix are loaded into Dart.
  Future<CatalogueFacets> facets(
    CatalogueQuery query,
  ) => database.transaction(() async {
    final active = await snapshot();
    if (active == null) return {};
    final (:join, :where, :args) = _scope(
      query,
      active.generation,
      applyFilters: false,
    );
    final result = <CatalogueFacet, List<String>>{};
    for (final facet in CatalogueFacet.values) {
      final expression = sql.facetValue(facet);
      final formats =
          "CASE WHEN e.kind='series' THEN (SELECT json_group_array(DISTINCT json_extract(format_book.descriptive_metadata, '\$.mediaType')) FROM catalogue_entries format_book WHERE format_book.account_id=e.account_id AND format_book.generation=e.generation AND format_book.kind='book' AND format_book.series_id=e.remote_id) ELSE json_array($expression) END";
      final value = facet == CatalogueFacet.mediaType
          ? 'f.value'
          : facet.multiple
          ? facet == CatalogueFacet.authors
                ? "json_extract(f.value, '\$.name')"
                : 'f.value'
          : expression;
      final rows = await database
          .customSelect(
            "SELECT DISTINCT CAST($value AS TEXT) AS value FROM catalogue_entries e $join ${facet == CatalogueFacet.mediaType
                ? 'JOIN json_each($formats) f'
                : facet.multiple
                ? 'JOIN json_each($expression) f'
                : ''} WHERE $where AND $value IS NOT NULL AND CAST($value AS TEXT) <> '' ORDER BY value COLLATE NOCASE",
            variables: args,
          )
          .get();
      if (rows.isNotEmpty) {
        result[facet] = rows.map((r) => r.read<String>('value')).toList();
      }
    }
    return result;
  });

  CatalogueItem _item(QueryRow row) {
    final descriptive = jsonDecode(
      row.read<String>('descriptive_metadata'),
    ) as Map<String, dynamic>;
    return _itemFrom(row, descriptive);
  }

  CatalogueItem _itemFrom(QueryRow row, Map<String, dynamic> descriptive) =>
      CatalogueItem(
        kind: CatalogueKind.values.byName(row.read<String>('kind')),
        id: row.read<String>('remote_id'),
        title: row.read<String>('title'),
        readingStatus:
            ReadingStatus.values
                .where(
                  (v) =>
                      v.name ==
                      (row.data['effective_reading_status'] ??
                          descriptive['readingStatus']),
                )
                .firstOrNull ??
            ReadingStatus.unread,
        readPage: descriptive['readPage'] as int?,
        readModified: descriptive['readModified'] as String?,
        sortTitle: row.read<String>('sort_title'),
        summary: row.read<String>('summary'),
        metadata: CatalogueMetadata.fromJson({
          ...descriptive,
          if (row.data['document_type'] case final String type)
            'mediaType': type,
        }),
        searchText: row.read<String>('search_text'),
        libraryId: row.readNullable<String>('library_id'),
        seriesId: row.readNullable<String>('series_id'),
        number: row.read<double>('number'),
        itemCount: row.read<int>('item_count'),
        pageCount: row.read<int>('page_count'),
        modified: row.read<int>('modified'),
        deleted: row.read<bool>('deleted'),
        available: row.read<bool>('available'),
        ordered: row.read<bool>('ordered'),
        membershipRemoved: row.read<bool>('membership_removed'),
      );

  Stream<Map<CatalogueKind, int>> overview() => watchPublications().asyncMap(
    (_) => database.transaction(() async {
      final active = await snapshot();
      if (active == null) return <CatalogueKind, int>{};
      final rows = await database
          .customSelect(
            'SELECT e.kind, COUNT(*) AS total FROM catalogue_entries e WHERE e.account_id=? AND e.generation=? AND e.available=1 AND e.deleted=0 AND ${_visible('e')} GROUP BY e.kind',
            variables: [Variable(accountId), Variable(active.generation)],
          )
          .get();
      return {
        for (final row in rows)
          CatalogueKind.values.byName(row.read<String>('kind')): row.read<int>(
            'total',
          ),
      };
    }),
  );

  Stream<CatalogueItem?> item(CatalogueKind kind, String id) =>
      _changesWithReadingState(reading: _showsReadingState(kind)).asyncMap(
        (_) => database.transaction(() async {
          final active = await snapshot();
          if (active == null) return null;
          final rows = await database
              .customSelect(
                '''SELECT e.*, 0 AS membership_removed
              ${_showsReadingState(kind) ? ', ${sql.readingStateProjection()} AS effective_reading_status' : ''}
              FROM catalogue_entries e WHERE e.account_id=? AND e.generation=? AND e.kind=? AND e.remote_id=? AND ${_visible('e')}''',
                variables: [
                  Variable(accountId),
                  Variable(active.generation),
                  Variable(kind.name),
                  Variable(id),
                ],
              )
              .get();
          return rows.isEmpty ? null : _item(rows.single);
        }),
      );

  static const _favoritesScope = 'catalogueFavorite';

  Stream<List<CatalogueItem>> watchFavorites() =>
      _changesWithReadingState(reading: true, favorites: true).asyncMap(
        (_) => database.transaction(() async {
          final active = await snapshot();
          if (active == null) return <CatalogueItem>[];
          final rows = await database
              .customSelect(
                '''SELECT e.*, 0 AS membership_removed,
                ${sql.readingStateProjection()} AS effective_reading_status
                FROM catalogue_entries e JOIN reading_preferences f
                  ON f.account_id=e.account_id AND f.scope=?
                  AND e.kind||':'||e.remote_id=f.scope_id
                WHERE e.account_id=? AND e.generation=?
                  AND e.kind IN ('book','series') AND e.available=1
                  AND ${_visible('e')}
                ORDER BY e.title COLLATE NOCASE, e.kind, e.remote_id''',
                variables: [
                  const Variable(_favoritesScope),
                  Variable(accountId),
                  Variable(active.generation),
                ],
              )
              .get();
          return rows.map(_item).toList();
        }),
      );

  Future<void> setFavorite(CatalogueItem item, {required bool favorite}) async {
    final table = database.readingPreferences;
    if (favorite) {
      await database
          .into(table)
          .insertOnConflictUpdate(
            ReadingPreferencesCompanion.insert(
              accountId: accountId,
              scope: _favoritesScope,
              scopeId: item.identity,
              payload: '',
            ),
          );
    } else {
      await (database.delete(table)..where(
            (row) =>
                row.accountId.equals(accountId) &
                row.scope.equals(_favoritesScope) &
                row.scopeId.equals(item.identity),
          ))
          .go();
    }
  }

  /// Value equality of two [watchSeriesLocalProgress] results.
  static bool sameProgress(
    Map<String, LocalVolumeProgress> a,
    Map<String, LocalVolumeProgress> b,
  ) =>
      a.length == b.length &&
      a.entries.every((entry) => b[entry.key] == entry.value);
}
