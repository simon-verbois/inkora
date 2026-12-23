import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

/// Non-secret profile metadata. Credentials belong in native secure storage.
class ServerProfiles extends Table {
  TextColumn get id => text()();
  TextColumn get displayName => text()();
  TextColumn get baseUrl => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Immutable staging/published snapshots. Account includes server and user identity.
class CatalogueEntries extends Table {
  TextColumn get accountId => text()();
  TextColumn get generation => text()();
  TextColumn get kind => text()();
  TextColumn get remoteId => text()();
  TextColumn get title => text()();
  TextColumn get sortTitle => text()();
  TextColumn get summary => text()();
  TextColumn get searchText => text()();
  TextColumn get libraryId => text().nullable()();
  TextColumn get seriesId => text().nullable()();
  RealColumn get number => real()();
  IntColumn get itemCount => integer()();
  IntColumn get pageCount => integer()();
  IntColumn get modified => integer()();
  BoolColumn get deleted => boolean()();
  BoolColumn get available => boolean()();
  BoolColumn get ordered => boolean()();
  TextColumn get descriptiveMetadata =>
      text().withDefault(const Constant('{}'))();
  @override
  Set<Column<Object>> get primaryKey => {accountId, generation, kind, remoteId};
}

class CatalogueMemberships extends Table {
  TextColumn get accountId => text()();
  TextColumn get generation => text()();
  TextColumn get groupKind => text()();
  TextColumn get groupId => text()();
  TextColumn get itemKind => text()();
  TextColumn get itemId => text()();
  IntColumn get position => integer()();
  BoolColumn get removed => boolean()();
  @override
  Set<Column<Object>> get primaryKey => {
    accountId,
    generation,
    groupKind,
    groupId,
    itemId,
  };
}

class CatalogueSnapshots extends Table {
  TextColumn get accountId => text()();
  TextColumn get generation => text()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {accountId};
}

@DataClassName('StoredReaderManifest')
class ReaderManifests extends Table {
  TextColumn get accountId => text()();
  TextColumn get bookId => text()();
  TextColumn get payload => text()();
  @override
  Set<Column<Object>> get primaryKey => {accountId, bookId};
}

class ReaderAssets extends Table {
  TextColumn get assetId => text()();
  TextColumn get tier => text()();
  TextColumn get accountId => text()();
  TextColumn get bookId => text()();
  TextColumn get revision => text()();
  IntColumn get pageIndex => integer()();
  TextColumn get representation => text()();
  TextColumn get checksum => text()();
  TextColumn get mediaType => text()();
  IntColumn get byteLength => integer()();
  DateTimeColumn get lastAccess => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {assetId, tier};
}

/// Published only after every file in a complete download has been verified.
class ReaderDownloads extends Table {
  TextColumn get accountId => text()();
  TextColumn get bookId => text()();
  TextColumn get revision => text()();
  @override
  Set<Column<Object>> get primaryKey => {accountId, bookId, revision};
}

class ReadingPreferences extends Table {
  TextColumn get accountId => text()();
  TextColumn get scope => text()();
  TextColumn get scopeId => text()();
  TextColumn get payload => text()();
  @override
  Set<Column<Object>> get primaryKey => {accountId, scope, scopeId};
}

class ReaderPositions extends Table {
  TextColumn get documentLocator => text().nullable()();
  TextColumn get accountId => text()();
  TextColumn get bookId => text()();
  TextColumn get revision => text()();
  IntColumn get pageIndex => integer()();
  RealColumn get fraction => real()();
  @override
  Set<Column<Object>> get primaryKey => {accountId, bookId};
}

class OfflineSettings extends Table {
  TextColumn get accountId => text()();
  IntColumn get quota => integer()();
  BoolColumn get wifiOnly => boolean()();
  @override
  Set<Column<Object>> get primaryKey => {accountId};
}

class DownloadJobs extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get bookId => text()();
  TextColumn get revision => text()();
  TextColumn get manifest => text()();
  TextColumn get state => text()();
  IntColumn get reservedBytes => integer()();
  IntColumn get attempt => integer().withDefault(const Constant(0))();
  IntColumn get retryAt => integer().withDefault(const Constant(0))();
  TextColumn get error => text().nullable()();
  @override
  Set<Column<Object>> get primaryKey => {id};
}

class DownloadParts extends Table {
  TextColumn get jobId => text()();
  IntColumn get pageIndex => integer()();
  TextColumn get path => text()();
  TextColumn get checksum => text()();
  TextColumn get mediaType => text()();
  IntColumn get byteLength => integer()();
  @override
  Set<Column<Object>> get primaryKey => {jobId, pageIndex};
}

class ProgressHeads extends Table {
  TextColumn get accountId => text()();
  TextColumn get bookId => text()();
  IntColumn get sequence => integer()();
  TextColumn get baseline => text().nullable()();

  /// The account's [ProgressHeadCounters] value when this head was inserted
  /// or its observed baseline last changed; stamped by triggers.
  IntColumn get changeStamp => integer().withDefault(const Constant(0))();
  @override
  Set<Column<Object>> get primaryKey => {accountId, bookId};
}

/// Account change counter of `progress_heads`. Triggers raise it in the same
/// statement as every head insertion, deletion, identity or baseline change;
/// sequence-only updates (local outbox appends) leave it unchanged.
class ProgressHeadCounters extends Table {
  TextColumn get accountId => text()();
  IntColumn get counter => integer()();
  @override
  Set<Column<Object>> get primaryKey => {accountId};
}

class ProgressEvents extends Table {
  TextColumn get documentLocator => text().nullable()();
  IntColumn get pageCount => integer()();
  TextColumn get accountId => text()();
  TextColumn get bookId => text()();
  IntColumn get sequence => integer()();
  TextColumn get revision => text()();
  IntColumn get pageIndex => integer()();
  RealColumn get fraction => real()();
  TextColumn get operation => text()();
  TextColumn get baseline => text().nullable()();
  TextColumn get state => text()();
  TextColumn get remote => text().nullable()();
  IntColumn get attempt => integer().withDefault(const Constant(0))();
  IntColumn get retryAt => integer().withDefault(const Constant(0))();
  @override
  Set<Column<Object>> get primaryKey => {accountId, bookId, sequence};
}

/// Device appearance/accessibility preferences; never stores credentials.
class AppPreferences extends Table {
  TextColumn get key => text()();
  TextColumn get payload => text()();
  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Account-scoped server reading shelf, independently refreshed from catalogue.
class ResumeSnapshots extends Table {
  TextColumn get accountId => text()();
  TextColumn get payload => text()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {accountId};
}

/// Account-scoped server Home shelves (recently added, released, updated or
/// read), one row per shelf. Written only by a complete successful fetch so the
/// last good shelf stays available offline.
class HomeShelfSnapshots extends Table {
  TextColumn get accountId => text()();
  TextColumn get shelf => text()();
  TextColumn get payload => text()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {accountId, shelf};
}

/// Book IDs of each account's server in-progress shelf (`\$.books` of
/// [ResumeSnapshots]), derived by triggers whenever a snapshot is written so
/// reading-state lookups use the primary key instead of scanning the payload.
class ResumeShelfBooks extends Table {
  TextColumn get accountId => text()();
  TextColumn get bookId => text()();
  @override
  Set<Column<Object>> get primaryKey => {accountId, bookId};
}

/// Only changes when effective unread/in-progress/completed state changes.
class BookReadingStates extends Table {
  TextColumn get accountId => text()();
  TextColumn get bookId => text()();
  TextColumn get status => text()();
  @override
  Set<Column<Object>> get primaryKey => {accountId, bookId};
}

class ReadingHistory extends Table {
  TextColumn get accountId => text()();
  TextColumn get bookId => text()();
  TextColumn get title => text()();
  DateTimeColumn get openedAt => dateTime()();
  @override
  Set<Column<Object>> get primaryKey => {accountId, bookId};
}

@DriftDatabase(
  tables: [
    ServerProfiles,
    CatalogueEntries,
    CatalogueMemberships,
    CatalogueSnapshots,
    ReaderManifests,
    ReaderAssets,
    ReaderDownloads,
    ReadingPreferences,
    ReaderPositions,
    OfflineSettings,
    DownloadJobs,
    DownloadParts,
    ProgressHeads,
    ProgressEvents,
    AppPreferences,
    ResumeSnapshots,
    ReadingHistory,
    BookReadingStates,
    ProgressHeadCounters,
    ResumeShelfBooks,
    HomeShelfSnapshots,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 13;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (migrator, from, to) => transaction(() async {
      if (from < 11) {
        await migrator.createTable(readingHistory);
        await migrator.createTable(bookReadingStates);
      }
      if (from < 13) await migrator.createTable(homeShelfSnapshots);
      if (from < 12) {
        await migrator.createTable(progressHeadCounters);
        await migrator.createTable(resumeShelfBooks);
      }
      if (from < 2) {
        await migrator.createTable(catalogueEntries);
        await migrator.createTable(catalogueMemberships);
        await migrator.createTable(catalogueSnapshots);
      }
      if (from < 3) {
        await migrator.createTable(readerManifests);
        await migrator.createTable(readerAssets);
        await migrator.createTable(readerDownloads);
        await migrator.createTable(readingPreferences);
        await migrator.createTable(readerPositions);
      }
      if (from < 4) {
        await migrator.createTable(offlineSettings);
        await migrator.createTable(downloadJobs);
        await migrator.createTable(downloadParts);
        await migrator.createTable(progressHeads);
        await migrator.createTable(progressEvents);
      }
      if (from < 5) await migrator.createTable(appPreferences);
      if (from < 6) await migrator.createTable(resumeSnapshots);
      if (from >= 2 && from < 7) {
        // An interrupted development upgrade can leave the new column with
        // the previous user_version. Preserve its data instead of adding twice.
        final columns = await customSelect(
          'PRAGMA table_info(catalogue_entries)',
        ).get();
        if (!columns.any(
          (row) => row.read<String>('name') == 'descriptive_metadata',
        )) {
          await migrator.addColumn(
            catalogueEntries,
            catalogueEntries.descriptiveMetadata,
          );
        }
      }
      if (from >= 3 && from < 10) {
        final columns = await customSelect(
          'PRAGMA table_info(reader_positions)',
        ).get();
        if (!columns.any(
          (row) => row.read<String>('name') == 'document_locator',
        )) {
          await migrator.addColumn(
            readerPositions,
            readerPositions.documentLocator,
          );
        }
      }
      if (from >= 4 && from < 10) {
        final columns = await customSelect('PRAGMA table_info(progress_events)')
            .get();
        if (!columns.any(
          (row) => row.read<String>('name') == 'document_locator',
        )) {
          await migrator.addColumn(
            progressEvents,
            progressEvents.documentLocator,
          );
        }
      }
      if (from >= 4 && from < 12) {
        await _changeStampsFromLegacySnapshots(migrator);
      }
      if (from >= 6 && from < 12) {
        await customStatement(
          _resumeShelfBooks(
            'r.account_id',
            'r.payload',
            source: 'resume_snapshots r,',
          ),
        );
      }
      if (from < 9) {
        // v8 was installed during favorites development. Advance the schema
        // rather than downgrading or recreating unrelated account/reader data.
        await customStatement('DROP TABLE IF EXISTS favorite_series');
        await customStatement(
          "DELETE FROM app_preferences WHERE substr(key, 1, 15) = 'favorites-sync:'",
        );
      }
    }),
    beforeOpen: (_) async {
      for (final trigger in _derivationTriggers) {
        await customStatement(trigger);
      }
      // Heads changed since a resume snapshot was captured.
      await customStatement(
        'CREATE INDEX IF NOT EXISTS progress_heads_changes ON progress_heads(account_id, change_stamp)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS download_retention_jobs ON download_jobs(account_id, state, book_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS reading_history_recent ON reading_history(account_id, opened_at DESC, book_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS catalogue_browse ON catalogue_entries(account_id, generation, kind, library_id, sort_title, remote_id)',
      );
      await customStatement(
        "CREATE INDEX IF NOT EXISTS catalogue_document_books ON catalogue_entries(account_id, generation, kind, COALESCE(json_extract(descriptive_metadata, '\$.mediaType'), ''), series_id, remote_id)",
      );
      // Mixed ebook/comic presentation sorts across kinds within one snapshot.
      await customStatement(
        'CREATE INDEX IF NOT EXISTS catalogue_reading_title ON catalogue_entries(account_id, generation, sort_title, remote_id, kind)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS catalogue_reading_modified ON catalogue_entries(account_id, generation, modified DESC, remote_id, kind)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS catalogue_series_books ON catalogue_entries(account_id, generation, kind, series_id, number, remote_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS reader_cache_lru ON reader_assets(tier, last_access)',
      );
      // Unfiltered all-library browse orders (title and recently updated).
      await customStatement(
        'CREATE INDEX IF NOT EXISTS catalogue_title ON catalogue_entries(account_id, generation, kind, sort_title, remote_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS catalogue_modified ON catalogue_entries(account_id, generation, kind, modified, remote_id)',
      );
      // Per-book download asset publication/removal/verification.
      await customStatement(
        'CREATE INDEX IF NOT EXISTS reader_assets_book ON reader_assets(tier, account_id, book_id, revision)',
      );
    },
  );

  /// v12: stamp each head against the legacy snapshot's captured baseline
  /// map, then replace the map by the counter it now corresponds to. A head
  /// whose baseline differs from the captured one gets stamp 1 (after the
  /// snapshot, as the old value comparison judged it), all others stamp 0;
  /// the account counter starts at 1 and the converted snapshot captured 0.
  Future<void> _changeStampsFromLegacySnapshots(Migrator migrator) async {
    final columns = await customSelect('PRAGMA table_info(progress_heads)')
        .get();
    if (!columns.any((row) => row.read<String>('name') == 'change_stamp')) {
      await migrator.addColumn(progressHeads, progressHeads.changeStamp);
    }
    // Drift records user_version after the transaction. An interruption in
    // between can leave a converted snapshot without its legacy baseline map.
    await customStatement(
      '''UPDATE progress_heads SET change_stamp = 1
      WHERE baseline IS NOT NULL AND EXISTS (SELECT 1 FROM resume_snapshots r
        WHERE r.account_id = progress_heads.account_id AND CASE
          WHEN json_valid(r.payload) THEN json_type(r.payload, '\$.baselines') IS NOT NULL
            OR json_type(r.payload, '\$.revision') IS NULL
          ELSE 0 END)
      AND baseline IS NOT (SELECT b.value FROM resume_snapshots r,
        json_each(CASE WHEN json_valid(r.payload) THEN r.payload ELSE '{}' END, '\$.baselines') b
        WHERE r.account_id = progress_heads.account_id AND b.key = progress_heads.book_id)''',
    );
    await customStatement(
      'INSERT OR IGNORE INTO progress_head_counters (account_id, counter) SELECT DISTINCT account_id, 1 FROM progress_heads',
    );
    await customStatement(
      "UPDATE resume_snapshots SET payload = json_set(json_remove(payload, '\$.baselines'), '\$.revision', 0) WHERE json_valid(payload) AND json_type(payload, '\$.baselines') IS NOT NULL",
    );
  }
}

/// Shelf book IDs of [payload] (a `resume_snapshots` payload expression)
/// for [account], read from [source] (empty inside triggers). Invalid JSON
/// and non-text IDs yield no rows, so a snapshot write can never fail here.
String _resumeShelfBooks(
  String account,
  String payload, {
  String source = '',
}) =>
    '''INSERT OR IGNORE INTO resume_shelf_books (account_id, book_id)
  SELECT $account, json_extract(b.value, '\$.id') FROM $source
    json_each(CASE WHEN json_valid($payload) THEN $payload ELSE '{}' END, '\$.books') b
  WHERE json_type(b.value, '\$.id') = 'text'
''';

/// Derived state maintained by SQLite in the same statement as the source
/// write, so every writer (repositories, sync, tests) keeps it exact. A
/// changed trigger body needs a `DROP TRIGGER` in a schema migration.
const _bumpHeadCounter =
    'INSERT INTO progress_head_counters (account_id, counter) VALUES (NEW.account_id, 1) ON CONFLICT(account_id) DO UPDATE SET counter = counter + 1';
const _stampHead =
    'UPDATE progress_heads SET change_stamp = (SELECT counter FROM progress_head_counters WHERE account_id = NEW.account_id) WHERE account_id = NEW.account_id AND book_id = NEW.book_id';
final _derivationTriggers = [
  '''CREATE TRIGGER IF NOT EXISTS progress_heads_inserted AFTER INSERT ON progress_heads
  BEGIN $_bumpHeadCounter; $_stampHead; END''',
  '''CREATE TRIGGER IF NOT EXISTS progress_heads_changed
  AFTER UPDATE OF account_id, book_id, baseline ON progress_heads
  WHEN OLD.baseline IS NOT NEW.baseline OR OLD.account_id IS NOT NEW.account_id
    OR OLD.book_id IS NOT NEW.book_id
  BEGIN
    INSERT INTO progress_head_counters (account_id, counter)
      SELECT OLD.account_id, 1 WHERE OLD.account_id IS NOT NEW.account_id
      ON CONFLICT(account_id) DO UPDATE SET counter = counter + 1;
    $_bumpHeadCounter; $_stampHead;
  END''',
  '''CREATE TRIGGER IF NOT EXISTS progress_heads_deleted AFTER DELETE ON progress_heads
  BEGIN
    INSERT INTO progress_head_counters (account_id, counter) VALUES (OLD.account_id, 1)
      ON CONFLICT(account_id) DO UPDATE SET counter = counter + 1;
  END''',
  '''CREATE TRIGGER IF NOT EXISTS resume_shelf_inserted AFTER INSERT ON resume_snapshots
  BEGIN
    DELETE FROM resume_shelf_books WHERE account_id = NEW.account_id;
    ${_resumeShelfBooks('NEW.account_id', 'NEW.payload')};
  END''',
  '''CREATE TRIGGER IF NOT EXISTS resume_shelf_updated
  AFTER UPDATE OF account_id, payload ON resume_snapshots
  BEGIN
    DELETE FROM resume_shelf_books WHERE account_id IN (OLD.account_id, NEW.account_id);
    ${_resumeShelfBooks('NEW.account_id', 'NEW.payload')};
  END''',
  '''CREATE TRIGGER IF NOT EXISTS resume_shelf_deleted AFTER DELETE ON resume_snapshots
  BEGIN DELETE FROM resume_shelf_books WHERE account_id = OLD.account_id; END''',
];

/// Open durable metadata storage away from evictable platform cache folders.
Future<AppDatabase> openAppDatabase() async {
  final directory = await getApplicationSupportDirectory();
  final file = File.fromUri(directory.uri.resolve('inkora.sqlite'));
  return AppDatabase(
    NativeDatabase.createInBackground(
      file,
      // WAL lets reads proceed during the frequent small locator/outbox/cache
      // index writes; NORMAL synchronous mode stays durable across app crashes
      // under WAL (only OS crash/power loss may roll back the latest commits).
      setup: (database) => database
        ..execute('PRAGMA journal_mode = WAL')
        ..execute('PRAGMA synchronous = NORMAL')
        ..execute('PRAGMA temp_store = MEMORY'),
    ),
  );
}

/// Emits once, then after every write to [tables]. Drift shares the stream of
/// identical SQL text regardless of `readsFrom`, so a constant `SELECT 1`
/// with different table sets would silently reuse the first registration's
/// tables. The statement therefore names its sorted table set.
Stream<void> watchTables(
  AppDatabase database,
  Set<ResultSetImplementation<dynamic, dynamic>> tables,
) {
  final names = [for (final table in tables) table.entityName]..sort();
  return database
      .customSelect(
        "SELECT '${names.join(',')}' AS watched_tables",
        readsFrom: tables,
      )
      .watch()
      .map((_) {});
}
