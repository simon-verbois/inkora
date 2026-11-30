import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/library/data/catalogue_store.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_filters.dart';
import 'package:inkora/reader/data/reader_store.dart';

import '../../../support/catalogue_fakes.dart';

String _payload(List<Object?> ids, {List<Object?> onDeck = const []}) =>
    jsonEncode({
      'books': [
        for (final id in ids) {'id': id, 'title': 'Shelf $id'},
      ],
      'onDeck': [
        for (final id in onDeck) {'id': id},
      ],
      'revision': 0,
    });

void main() {
  late AppDatabase database;
  setUp(() => database = AppDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  Future<void> write(String account, String payload) => database
      .into(database.resumeSnapshots)
      .insertOnConflictUpdate(
        ResumeSnapshotsCompanion.insert(
          accountId: account,
          payload: payload,
          updatedAt: DateTime.utc(2026),
        ),
      );

  Future<Set<String>> shelf(String account) async => {
    for (final row in await (database.select(
      database.resumeShelfBooks,
    )..where((row) => row.accountId.equals(account))).get())
      row.bookId,
  };

  test('shelf books follow every snapshot write of their account', () async {
    await write('account', _payload(['a', 'b', 7, null], onDeck: ['deck']));
    await write('other', _payload(['a', 'x']));
    expect(await shelf('account'), {'a', 'b'});
    await write('account', _payload(['b', 'c']));
    expect(await shelf('account'), {'b', 'c'});
    expect(await shelf('other'), {'a', 'x'});
    // A malformed payload never fails the write; it lists no books.
    await write('account', '{not json');
    expect(await shelf('account'), isEmpty);
    await write('account', _payload(['d']));
    await database.customStatement(
      "DELETE FROM resume_snapshots WHERE account_id = 'account'",
    );
    expect(await shelf('account'), isEmpty);
    expect(await shelf('other'), {'a', 'x'});
    final reader = ReaderStore(database, 'other');
    expect(await reader.hasServerResume('x'), isTrue);
    expect(await reader.hasServerResume('d'), isFalse);
  });

  test('the reading-status filter looks the shelf up by key', () async {
    final store = CatalogueStore(database, 'account');
    await store.stage('g', [
      for (var s = 0; s < 3; s++)
        entry('series-$s', kind: CatalogueKind.series),
      for (var b = 0; b < 30; b++)
        entry(
          'book-$b',
          seriesId: 'series-${b ~/ 10}',
          number: (b % 10).toDouble(),
        ),
    ]);
    await store.publish('g', DateTime.utc(2026), () => true);
    await write('account', _payload(['book-3', 'book-25', 'elsewhere']));
    Future<List<String>> ids(CatalogueKind kind, ReadingStatus status) async =>
        [
          for (final item in (await store.read(
            CatalogueQuery(
              kind: kind,
              filters: MetadataFilters(readingStatus: status),
            ),
          )).items)
            item.id,
        ]..sort();
    expect(await ids(CatalogueKind.book, ReadingStatus.inProgress), [
      'book-25',
      'book-3',
    ]);
    expect(await ids(CatalogueKind.series, ReadingStatus.inProgress), [
      'series-0',
      'series-2',
    ]);
    expect(await ids(CatalogueKind.series, ReadingStatus.unread), ['series-1']);

    final plan =
        (await database
                .customSelect(
                  "EXPLAIN QUERY PLAN SELECT ${CatalogueStore.readingState('e')} FROM catalogue_entries e WHERE e.account_id = 'account'",
                )
                .get())
            .map((row) => row.read<String>('detail'))
            .join('\n');
    expect(plan, contains('SEARCH r USING'));
    expect(plan, isNot(contains('resume_snapshots')));
    expect(plan, isNot(contains('json_each')));
  });
}
