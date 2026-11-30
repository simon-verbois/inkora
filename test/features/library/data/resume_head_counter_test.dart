import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/library/data/catalogue_store.dart';
import 'package:inkora/features/library/data/resume_repository.dart';
import 'package:inkora/offline/data/progress_store.dart';
import 'package:inkora/offline/domain/progress.dart';
import 'package:inkora/reader/data/reader_store.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';

import '../../../support/connection_fakes.dart';
import '../../../support/reader_fakes.dart';

Map<String, dynamic> _shelf({bool empty = false}) {
  final shelf = jsonDecode(
    File('test/fixtures/komga/1.28.1/resume-books.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  return empty
      ? {
          ...shelf,
          'content': <Object?>[],
          'totalElements': 0,
          'totalPages': 0,
          'numberOfElements': 0,
        }
      : shelf;
}

/// Rows returned by statements reading `progress_heads` itself (not joins of
/// the bounded local-resume query, nor the counter row).
final class _HeadReads extends QueryInterceptor {
  int rows = 0;
  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final result = await super.runSelect(executor, statement, args);
    if (statement.contains(RegExp(r'FROM progress_heads\b'))) {
      rows += result.length;
    }
    return result;
  }
}

void main() {
  late AppDatabase database;
  late CatalogueStore catalogue;
  late ProgressStore progress;
  late _HeadReads reads;
  final repositories = <ResumeRepository>[];
  final firstBook = (_shelf()['content'] as List).first as Map<String, dynamic>;
  final bookId = firstBook['id'] as String;

  setUp(() {
    reads = _HeadReads();
    database = AppDatabase(NativeDatabase.memory().interceptWith(reads));
    catalogue = CatalogueStore(database, 'account');
    progress = ProgressStore(database, 'account');
  });
  tearDown(() async {
    for (final repository in repositories) {
      repository.close();
      repository.client.close();
    }
    repositories.clear();
    await database.close();
  });

  ResumeRepository repositoryWith(
    FutureOr<ResponseBody> Function(RequestOptions options) handler,
  ) {
    final repository = ResumeRepository(
      catalogue,
      fixtureClient(
        savedSession.endpoint,
        savedSession.credentials,
        FixtureAdapter(handler),
      ),
      isCurrent: () => true,
    );
    repositories.add(repository);
    return repository;
  }

  ResumeRepository serving() => repositoryWith(
    (options) =>
        jsonResponse(_shelf(empty: options.uri.path.endsWith('/ondeck'))),
  );

  /// Refreshes block inside their GETs until the returned completer, then
  /// serve an empty shelf, so a publication is visible in the stored row.
  ({ResumeRepository repository, Future<void> started, Completer<void> release})
  held() {
    final started = Completer<void>();
    final release = Completer<void>();
    final repository = repositoryWith((options) async {
      if (!started.isCompleted) started.complete();
      await release.future;
      return jsonResponse(_shelf(empty: true));
    });
    return (repository: repository, started: started.future, release: release);
  }

  Future<int> counter([String account = 'account']) async =>
      (await database
              .customSelect(
                'SELECT counter FROM progress_head_counters WHERE account_id = ?',
                variables: [Variable(account)],
              )
              .getSingleOrNull())
          ?.read<int>('counter') ??
      0;

  Future<Map<String, dynamic>> payload() async => jsonDecode(
    (await database.select(database.resumeSnapshots).getSingle()).payload,
  ) as Map<String, dynamic>;

  Future<ReaderManifest> shelfBookManifest() async {
    await catalogue.stage('g', [parseResumeEntry(firstBook).item]);
    await catalogue.publish('g', DateTime.now(), () => true);
    final manifest = readerManifest(account: 'account', book: bookId);
    await ReaderStore(database, 'account').saveManifest(manifest);
    return manifest;
  }

  ProgressSnapshot acknowledged(ReaderManifest manifest, String version) =>
      ProgressSnapshot(
        revision: manifest.revision,
        pageIndex: 3,
        completed: true,
        version: version,
      );

  test('unchanged history heads are never read by refresh or Home', () async {
    await database.customStatement("""
      WITH RECURSIVE history(i) AS (
        SELECT 1 UNION ALL SELECT i + 1 FROM history WHERE i < 2048
      )
      INSERT INTO progress_heads(account_id, book_id, sequence, baseline)
      SELECT 'account', 'history-' || i, i,
        json_object('revision', 'r', 'page', i, 'completed', json('false'))
      FROM history
    """);
    expect(await counter(), 2048);
    final repository = serving();
    reads.rows = 0;
    await repository.refresh();
    expect(await payload(), {
      'books': isA<List<Object?>>(),
      'onDeck': isA<List<Object?>>(),
      'revision': 2048,
    });
    expect(await repository.watch().first, hasLength(6));
    expect(reads.rows, 0);

    // An identical poll result leaves the stored snapshot untouched.
    final stored = await database.select(database.resumeSnapshots).getSingle();
    await repository.refresh(force: true);
    expect(await database.select(database.resumeSnapshots).getSingle(), stored);
    expect(reads.rows, 0);

    // One re-observed head is the only head row read afterwards.
    await progress.observe(
      'history-7',
      const ProgressSnapshot(revision: 'r', pageIndex: 8, version: 'new'),
    );
    expect(await repository.watch().first, hasLength(6));
    expect(reads.rows, 1);
  });

  test('every head insertion, deletion and baseline change is counted; '
      'outbox appends are not', () async {
    final manifest = await shelfBookManifest();
    await progress.save(manifest, ReaderLocator(1));
    expect(await counter(), 1, reason: 'first local save inserts a head');
    await progress.save(manifest, ReaderLocator(2));
    await progress.save(
      manifest,
      ReaderLocator(0),
      operation: ProgressOperation.rewind,
    );
    expect(await counter(), 1, reason: 'sequence-only appends');
    await progress.mark([
      const ProgressMark(bookId: 'marked', pageCount: 10),
    ], read: true);
    expect(await counter(), 2, reason: 'a mark inserts a head');
    await progress.mark([
      const ProgressMark(bookId: 'marked', pageCount: 10),
    ], read: false);
    expect(await counter(), 2);

    for (final replayed in await progress.pending()) {
      if (replayed.bookId != bookId) continue;
      await progress.acknowledge(replayed, acknowledged(manifest, 'one'));
    }
    expect(await counter(), 3, reason: 'replay acknowledgements');
    await progress.observe(bookId, acknowledged(manifest, 'one'));
    expect(await counter(), 3, reason: 'identical observation');
    await progress.seedServerLocator(
      manifest,
      ProgressSnapshot(
        revision: manifest.revision,
        pageIndex: 1,
        version: 'remote',
      ),
    );
    expect(await counter(), 4, reason: 'remote revision observed');

    // Other account writes never disturb this account's counter.
    await ProgressStore(database, 'other').observe(
      bookId,
      const ProgressSnapshot(revision: 'r', pageIndex: 1, version: 'x'),
    );
    expect(await counter(), 4);
    expect(await counter('other'), 1);

    await database.customStatement(
      "UPDATE progress_heads SET book_id = 'renamed' WHERE account_id = 'account' AND book_id = 'marked'",
    );
    expect(await counter(), 5, reason: 'identity change');
    await database.customStatement(
      "DELETE FROM progress_heads WHERE account_id = 'account' AND book_id = 'renamed'",
    );
    expect(await counter(), 6, reason: 'deletion');
    final head = await (database.select(
      database.progressHeads,
    )..where((row) => row.bookId.equals(bookId))).get();
    expect(
      head.where((row) => row.accountId == 'account').single.changeStamp,
      4,
    );
  });

  group('a refresh in flight', () {
    test('keeps the previous shelf across a replay acknowledgement, which '
        'bridges until the next fetch', () async {
      final manifest = await shelfBookManifest();
      await progress.save(manifest, ReaderLocator(1));
      await serving().refresh();
      final initial = await database
          .select(database.resumeSnapshots)
          .getSingle();
      final (:repository, :started, :release) = held();
      final refresh = repository.refresh();
      await started;
      final intent = (await progress.pending()).single;
      await progress.acknowledge(intent, acknowledged(manifest, 'ack'));
      release.complete();
      await refresh;
      expect(
        await database.select(database.resumeSnapshots).getSingle(),
        initial,
      );
      // The acknowledged completion was observed after the stored shelf.
      expect(
        (await repository.watch().first).map((entry) => entry.item.id),
        isNot(contains(bookId)),
      );
      // A fresh shelf captures the counter: server authority returns.
      await serving().refresh();
      expect((await payload())['revision'], await counter());
      expect(
        (await repository.watch().first).map((entry) => entry.item.id),
        contains(bookId),
      );
    });

    test('keeps the previous shelf across a remote revision', () async {
      final manifest = await shelfBookManifest();
      await serving().refresh();
      final initial = await database
          .select(database.resumeSnapshots)
          .getSingle();
      final (:repository, :started, :release) = held();
      final refresh = repository.refresh();
      await started;
      await progress.seedServerLocator(
        manifest,
        ProgressSnapshot(
          revision: manifest.revision,
          pageIndex: 2,
          version: 'remote',
        ),
      );
      release.complete();
      await refresh;
      expect(
        await database.select(database.resumeSnapshots).getSingle(),
        initial,
      );
    });

    test('publishes across a local outbox append, which pending intents '
        'already override', () async {
      final manifest = await shelfBookManifest();
      await progress.save(manifest, ReaderLocator(1));
      final (:repository, :started, :release) = held();
      final refresh = repository.refresh();
      await started;
      await progress.save(manifest, ReaderLocator(2, .5));
      release.complete();
      await refresh;
      expect((await payload())['books'], isEmpty);
      expect((await payload())['revision'], 1);
      final entry = (await repository.watch().first).firstWhere(
        (entry) => entry.item.id == bookId,
      );
      expect(entry.fraction, .5);
    });
  });
}
