import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/storage/app_database.dart';

/// Builds a database at [version] from the current schema: tables and columns
/// added after it are removed, rows are inserted with the older shape.
Future<File> _legacy(
  int version, {
  required bool documentLocators,
  Future<void> Function(AppDatabase database)? rows,
}) async {
  final folder = await Directory.systemTemp.createTemp('inkora-v$version-');
  addTearDown(() => folder.delete(recursive: true));
  final file = File('${folder.path}/database.sqlite');
  final database = AppDatabase(NativeDatabase(file));
  try {
    for (final trigger in [
      'progress_heads_inserted',
      'progress_heads_changed',
      'progress_heads_deleted',
      'resume_shelf_inserted',
      'resume_shelf_updated',
      'resume_shelf_deleted',
    ]) {
      await database.customStatement('DROP TRIGGER $trigger');
    }
    await database.customStatement('DROP INDEX progress_heads_changes');
    await database.customStatement(
      'ALTER TABLE progress_heads DROP COLUMN change_stamp',
    );
    await database.customStatement('DROP TABLE progress_head_counters');
    await database.customStatement('DROP TABLE resume_shelf_books');
    if (version < 11) {
      await database.customStatement('DROP TABLE reading_history');
      await database.customStatement('DROP TABLE book_reading_states');
    }
    await rows?.call(database);
    if (!documentLocators) {
      await database.customStatement(
        'ALTER TABLE reader_positions DROP COLUMN document_locator',
      );
      await database.customStatement(
        'ALTER TABLE progress_events DROP COLUMN document_locator',
      );
      await database.customStatement(
        "INSERT INTO reader_positions (account_id,book_id,revision,page_index,fraction) VALUES ('account', 'book', 'revision', 4, 0.25)",
      );
      await database.customStatement(
        "INSERT INTO progress_events (account_id,book_id,sequence,revision,page_index,fraction,operation,state,page_count) VALUES ('account', 'book', 1, 'revision', 4, 0.25, 'advance', 'queued', 12)",
      );
    } else {
      await database.customStatement(
        "INSERT INTO reader_positions (account_id,book_id,revision,page_index,fraction,document_locator) VALUES ('account', 'book', 'revision', 4, 0.25, 'locator-a')",
      );
      await database.customStatement(
        "INSERT INTO progress_events (account_id,book_id,sequence,revision,page_index,fraction,operation,state,page_count,document_locator) VALUES ('account', 'book', 1, 'revision', 4, 0.25, 'advance', 'queued', 12, 'locator-b')",
      );
    }
    await database.customStatement('PRAGMA user_version=$version');
  } finally {
    await database.close();
  }
  return file;
}

Future<void> _expectCurrent(
  File file, {
  required String? positionLocator,
  required String? eventLocator,
}) async {
  // Reopening must not run any step twice (no duplicate column).
  for (var open = 0; open < 2; open++) {
    final database = AppDatabase(NativeDatabase(file));
    try {
      final version = await database
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(version.read<int>('user_version'), 12);
      final position = await database
          .select(database.readerPositions)
          .getSingle();
      expect(position.pageIndex, 4);
      expect(position.fraction, .25);
      expect(position.documentLocator, positionLocator);
      final event = await database.select(database.progressEvents).getSingle();
      expect(event.state, 'queued');
      expect(event.pageCount, 12);
      expect(event.documentLocator, eventLocator);
      expect(await database.select(database.readingHistory).get(), isEmpty);
      expect(await database.select(database.bookReadingStates).get(), isEmpty);
    } finally {
      await database.close();
    }
  }
}

void main() {
  test(
    'v9 upgrade adds ebook locators and keeps positions and the outbox',
    () async {
      final file = await _legacy(9, documentLocators: false);
      await _expectCurrent(file, positionLocator: null, eventLocator: null);
      final database = AppDatabase(NativeDatabase(file));
      addTearDown(database.close);
      await database.customStatement(
        "UPDATE reader_positions SET document_locator = 'written'",
      );
      expect(
        (await database.select(database.readerPositions).getSingle())
            .documentLocator,
        'written',
      );
    },
  );

  test(
    'an interrupted v9 upgrade keeps already added ebook locators',
    () async {
      final file = await _legacy(9, documentLocators: true);
      await _expectCurrent(
        file,
        positionLocator: 'locator-a',
        eventLocator: 'locator-b',
      );
    },
  );

  test('v10 upgrade keeps ebook locators and adds reading history', () async {
    final file = await _legacy(10, documentLocators: true);
    await _expectCurrent(
      file,
      positionLocator: 'locator-a',
      eventLocator: 'locator-b',
    );
  });

  for (final alreadyConverted in [false, true]) {
    test(
      'v12 resumes safely with an already converted snapshot: $alreadyConverted',
      () async {
        const baseline = '{"revision":"r","page":1,"completed":false}';
        final file = await _legacy(
          11,
          documentLocators: true,
          rows: (database) async {
            await database.customStatement(
              'INSERT INTO progress_heads (account_id, book_id, sequence, baseline) VALUES (?, ?, 1, ?)',
              ['account', 'book', baseline],
            );
            await database.customStatement(
              'INSERT INTO resume_snapshots (account_id, payload, updated_at) VALUES (?, ?, ?)',
              [
                'account',
                jsonEncode({
                  'books': [
                    {'id': 'book'},
                  ],
                  if (alreadyConverted)
                    'revision': 0
                  else
                    'baselines': {'book': baseline},
                }),
                DateTime.utc(2026).toIso8601String(),
              ],
            );
            if (!alreadyConverted) {
              await database.customStatement('''
              CREATE TRIGGER interrupt_migration BEFORE UPDATE ON resume_snapshots
              BEGIN SELECT RAISE(ABORT, 'interrupted migration'); END
            ''');
            }
          },
        );
        if (!alreadyConverted) {
          final interrupted = AppDatabase(NativeDatabase(file));
          try {
            await expectLater(
              interrupted.customSelect('SELECT 1').get(),
              throwsA(isA<Exception>()),
            );
          } finally {
            await interrupted.close();
          }
        }

        final reopened = AppDatabase(
          NativeDatabase(
            file,
            setup: (database) {
              if (alreadyConverted) return;
              // The failure came after the new column was added. Both DDL and data
              // changes must roll back, leaving the old schema ready for retry.
              expect(
                database.select('PRAGMA user_version').single['user_version'],
                11,
              );
              expect(
                database
                    .select('PRAGMA table_info(progress_heads)')
                    .map((row) => row['name']),
                isNot(contains('change_stamp')),
              );
              database.execute('DROP TRIGGER interrupt_migration');
            },
          ),
        );
        addTearDown(reopened.close);
        expect(
          (await reopened.select(reopened.progressHeads).getSingle())
              .changeStamp,
          0,
        );
        expect(
          (await reopened.select(reopened.resumeShelfBooks).getSingle()).bookId,
          'book',
        );
        final snapshot = await reopened
            .select(reopened.resumeSnapshots)
            .getSingle();
        expect(jsonDecode(snapshot.payload), {
          'books': [
            {'id': 'book'},
          ],
          'revision': 0,
        });
      },
    );
  }

  test('v11 upgrade converts captured baselines to head change stamps and '
      'derives the shelf books', () async {
    String observed(int page) => jsonEncode({
      'revision': 'r',
      'page': page,
      'completed': false,
      'version': 'v$page',
    });
    final file = await _legacy(
      11,
      documentLocators: true,
      rows: (database) async {
        for (final (account, book, baseline) in [
          ('account', 'same', observed(1)),
          ('account', 'acknowledged-later', observed(3)),
          ('account', 'observed-later', observed(4)),
          ('account', 'never-observed', null),
          ('no-shelf', 'other', observed(5)),
        ]) {
          await database.customStatement(
            'INSERT INTO progress_heads (account_id, book_id, sequence, baseline) VALUES (?, ?, 1, ?)',
            [account, book, baseline],
          );
        }
        await database.customStatement(
          'INSERT INTO resume_snapshots (account_id, payload, updated_at) VALUES (?, ?, ?)',
          [
            'account',
            jsonEncode({
              'books': [
                {'id': 'shelf-a'},
                {'id': 'shelf-b'},
                {'id': 7},
              ],
              'onDeck': [
                {'id': 'deck'},
              ],
              'baselines': {
                'same': observed(1),
                'acknowledged-later': observed(2),
                'never-observed': null,
              },
            }),
            DateTime.utc(2026).toIso8601String(),
          ],
        );
      },
    );
    await _expectCurrent(
      file,
      positionLocator: 'locator-a',
      eventLocator: 'locator-b',
    );
    final database = AppDatabase(NativeDatabase(file));
    addTearDown(database.close);
    final stamps = {
      for (final head in await database.select(database.progressHeads).get())
        '${head.accountId}/${head.bookId}': head.changeStamp,
    };
    expect(stamps, {
      'account/same': 0,
      'account/acknowledged-later': 1,
      'account/observed-later': 1,
      'account/never-observed': 0,
      'no-shelf/other': 0,
    });
    expect(
      {
        for (final row
            in await database.select(database.progressHeadCounters).get())
          row.accountId: row.counter,
      },
      {'account': 1, 'no-shelf': 1},
    );
    final payload = jsonDecode(
      (await database.select(database.resumeSnapshots).getSingle()).payload,
    ) as Map<String, dynamic>;
    expect(payload, isNot(contains('baselines')));
    expect(payload['revision'], 0);
    expect(payload['books'], hasLength(3));
    expect(
      [
        for (final row
            in await database.select(database.resumeShelfBooks).get())
          row.bookId,
      ]..sort(),
      ['shelf-a', 'shelf-b'],
    );
    // Upgraded databases maintain both derivations from now on.
    await database.customStatement(
      "UPDATE progress_heads SET baseline = 'changed' WHERE book_id = 'same'",
    );
    expect(
      (await (database.select(
        database.progressHeads,
      )..where((row) => row.bookId.equals('same'))).getSingle()).changeStamp,
      2,
    );
    await database.customStatement('UPDATE resume_snapshots SET payload = ?', [
      jsonEncode({
        'books': [
          {'id': 'shelf-c'},
        ],
        'revision': 2,
      }),
    ]);
    expect(
      (await database.select(database.resumeShelfBooks).getSingle()).bookId,
      'shelf-c',
    );
  });
}
