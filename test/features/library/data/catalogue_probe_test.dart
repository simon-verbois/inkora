import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/errors/failure_kind.dart';
import 'package:inkora/core/network/komga/api_failure.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/library/data/catalogue_repository.dart';
import 'package:inkora/features/library/data/catalogue_store.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_filters.dart';

import '../../../support/catalogue_fakes.dart';

/// A remote that can also fingerprint its content, as Komga does with a few
/// one-item requests.
final class ProbingRemote extends FakeCatalogueRemote
    implements CatalogueProbeSource {
  int probes = 0;
  bool failProbe = false;

  @override
  Future<CatalogueProbe> probe() async {
    probes++;
    if (failProbe) {
      throw const ApiFailure(FailureKind.offlineUnavailable, 'offline');
    }
    KindSignature of(CatalogueKind kind) {
      final live = (items[kind] ?? []).where((item) => item.available);
      return KindSignature(
        live.length,
        live.fold<int>(0, (a, b) => b.modified > a ? b.modified : a),
      );
    }

    final read = (items[CatalogueKind.book] ?? []).where(
      (item) => item.readingStatus != ReadingStatus.unread,
    );
    return CatalogueProbe(
      libraries: libraryFingerprints(items[CatalogueKind.library] ?? []),
      kinds: {
        for (final kind in [
          CatalogueKind.series,
          CatalogueKind.book,
          CatalogueKind.collection,
          CatalogueKind.readlist,
        ])
          kind: of(kind),
      },
      progress: KindSignature(
        read.length,
        read.fold<int>(
          0,
          (a, b) => readTimestamp(b.readModified) > a
              ? readTimestamp(b.readModified)
              : a,
        ),
      ),
    );
  }
}

CatalogueItem _book(
  String id, {
  int modified = 1000,
  ReadingStatus status = ReadingStatus.unread,
  String? readModified,
}) => CatalogueItem(
  kind: CatalogueKind.book,
  id: id,
  title: id,
  libraryId: 'library-a',
  seriesId: 'series-a',
  pageCount: 10,
  modified: modified,
  readingStatus: status,
  readModified: readModified,
);

void main() {
  late AppDatabase database;
  late CatalogueStore store;
  late ProbingRemote remote;
  late CatalogueRepository repository;
  var now = DateTime.utc(2026, 12, 5, 12);
  setUp(() async {
    now = DateTime.utc(2026, 12, 5, 12);
    database = AppDatabase(NativeDatabase.memory());
    store = CatalogueStore(database, 'server-a/user-a');
    remote = ProbingRemote();
    remote.items[CatalogueKind.library] = [
      entry('library-a', kind: CatalogueKind.library, title: 'Mangas'),
    ];
    remote.items[CatalogueKind.series] = [
      entry('series-a', kind: CatalogueKind.series, modified: 900),
    ];
    remote.items[CatalogueKind.book] = [
      _book('b1'),
      _book(
        'b2',
        status: ReadingStatus.inProgress,
        readModified: '2026-12-01T10:00:00Z',
      ),
    ];
    repository = CatalogueRepository(store, remote, now: () => now);
    await repository.refresh();
    remote.calls = 0;
    remote.probes = 0;
    // Past the 15-minute freshness window the repository must decide.
    now = now.add(const Duration(minutes: 20));
  });
  tearDown(() async {
    repository.close();
    await database.close();
  });

  Future<String> generation() async => (await store.snapshot())!.generation;

  test('an unchanged server costs one probe and no download', () async {
    final before = await generation();
    await repository.refreshIfStale();
    expect(remote.probes, 1);
    expect(remote.calls, 0, reason: 'no catalogue page fetched');
    expect(await generation(), before, reason: 'nothing republished');
  });

  test('the stored fingerprint equals the server one', () async {
    final local = (await store.probe())!;
    expect(local.matches(await remote.probe()), isTrue);
    expect(local.kinds[CatalogueKind.book], const KindSignature(2, 1000));
    expect(local.progress.total, 1);
  });

  test('a new book triggers the full refresh', () async {
    remote.items[CatalogueKind.book]!.add(_book('b3', modified: 2000));
    final before = await generation();
    await repository.refreshIfStale();
    expect(remote.calls, greaterThan(0));
    expect(await generation(), isNot(before));
    expect(
      (await store.read(const CatalogueQuery(kind: CatalogueKind.book))).total,
      3,
    );
  });

  test('a removed book triggers the full refresh', () async {
    remote.items[CatalogueKind.book]!.removeLast();
    await repository.refreshIfStale();
    expect(remote.calls, greaterThan(0));
  });

  test('a renamed library triggers the full refresh', () async {
    remote.items[CatalogueKind.library] = [
      entry('library-a', kind: CatalogueKind.library, title: 'Comics'),
    ];
    await repository.refreshIfStale();
    expect(remote.calls, greaterThan(0));
  });

  test('progress made on another device triggers the full refresh', () async {
    final books = remote.items[CatalogueKind.book]!;
    books[0] = _book(
      'b1',
      status: ReadingStatus.completed,
      readModified: '2026-12-05T11:00:00Z',
    );
    await repository.refreshIfStale();
    expect(remote.calls, greaterThan(0));
    // The refreshed snapshot now matches, so the next check is free again.
    remote.calls = 0;
    now = now.add(const Duration(minutes: 20));
    await repository.refreshIfStale();
    expect(remote.calls, 0);
  });

  test('retained unavailable rows never look like server items', () async {
    remote.items[CatalogueKind.book]!.removeLast();
    await repository.refresh();
    // The removed book stays in the snapshot as an unavailable row.
    remote.calls = 0;
    now = now.add(const Duration(minutes: 20));
    await repository.refreshIfStale();
    expect(remote.calls, 0, reason: 'fingerprints still agree');
  });

  test('a failing probe falls back to the full refresh', () async {
    remote.failProbe = true;
    await repository.refreshIfStale();
    expect(remote.probes, 1);
    expect(remote.calls, greaterThan(0));
  });

  test('a remote without probe support always refreshes', () async {
    final plain = FakeCatalogueRemote()
      ..items.addAll(remote.items.map((k, v) => MapEntry(k, [...v])));
    final other = CatalogueRepository(store, plain, now: () => now);
    addTearDown(other.close);
    await other.refreshIfStale();
    expect(plain.calls, greaterThan(0));
  });
}
