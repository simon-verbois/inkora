import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/library/application/series_actions.dart';
import 'package:inkora/offline/data/download_ahead_store.dart';
import 'package:inkora/offline/data/download_retention_store.dart';
import 'package:inkora/offline/data/download_rules_store.dart';
import 'package:inkora/offline/data/download_store.dart';
import 'package:inkora/offline/data/progress_store.dart';
import 'package:inkora/offline/domain/progress.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';

import '../support/reader_fakes.dart';

void main() {
  late Directory root;
  late AppDatabase database;
  late DownloadStore downloads;
  late DownloadRetentionStore retention;
  late DownloadRulesStore rules;
  late ProgressStore progress;
  final start = DateTime.utc(2030);

  Future<void> complete(ReaderManifest manifest) async {
    final id = await downloads.enqueue(manifest);
    await downloads.state(id, DownloadState.complete);
    await progress.observe(
      manifest.bookId,
      ProgressSnapshot(
        revision: manifest.revision,
        pageIndex: 3,
        completed: true,
      ),
    );
    await retention.readingStateChanged(manifest.bookId, now: start);
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('inkora-rules-');
    database = AppDatabase(NativeDatabase(File('${root.path}/test.sqlite')));
    downloads = DownloadStore(
      database,
      'reader-account',
      Directory('${root.path}/staging'),
    );
    retention = DownloadRetentionStore(database, 'reader-account');
    rules = DownloadRulesStore(database);
    progress = ProgressStore(database, 'reader-account');
  });
  tearDown(() async {
    await database.close();
    await root.delete(recursive: true);
  });

  group('device defaults', () {
    test('are off, survive reopen and reject unknown values', () async {
      expect(await rules.load(), const DownloadRules());
      await rules.save(
        const DownloadRules(
          keepAhead: 3,
          removeFinished: true,
          removeAfter: Duration(days: 7),
        ),
      );
      await database.close();
      database = AppDatabase(NativeDatabase(File('${root.path}/test.sqlite')));
      rules = DownloadRulesStore(database);
      final loaded = await rules.load();
      expect(loaded.keepAhead, 3);
      expect(loaded.removeFinished, isTrue);
      expect(loaded.removeAfter, const Duration(days: 7));
      expect(
        DownloadRules.fromJson({
          'keepAhead': 5,
          'removeFinished': 'yes',
          'removeAfterHours': 3,
        }),
        const DownloadRules(),
      );
      expect(DownloadRules.fromJson('garbage'), const DownloadRules());
    });

    test('an unchanged save does not wake watchers', () async {
      final seen = <DownloadRules>[];
      final sub = rules.watch().listen(seen.add);
      addTearDown(sub.cancel);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await rules.save(const DownloadRules(keepAhead: 2));
      await rules.save(const DownloadRules(keepAhead: 2));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(seen, [const DownloadRules(), const DownloadRules(keepAhead: 2)]);
    });

    test('the removal delay is 24 hours unless the default rule is on', () {
      expect(const DownloadRules().effectiveRemoval, const Duration(hours: 24));
      expect(
        const DownloadRules(removeAfter: Duration(hours: 1)).effectiveRemoval,
        const Duration(hours: 24),
      );
      expect(
        const DownloadRules(
          removeFinished: true,
          removeAfter: Duration(hours: 1),
        ).effectiveRemoval,
        const Duration(hours: 1),
      );
    });
  });

  group('finished-volume removal', () {
    test('without a default or a series rule nothing is removed', () async {
      await complete(readerManifest());
      expect(await retention.enabled('series'), isFalse);
      expect(
        await retention.due(now: start.add(const Duration(days: 30))),
        isEmpty,
      );
    });

    test('a series without a rule follows the default and its delay', () async {
      final manifest = readerManifest();
      await complete(manifest);
      await rules.save(
        const DownloadRules(
          removeFinished: true,
          removeAfter: Duration(days: 7),
        ),
      );
      expect(await retention.enabled('series'), isTrue);
      expect(await retention.explicit('series'), isNull);
      expect(
        await retention.due(now: start.add(const Duration(days: 6))),
        isEmpty,
      );
      expect(
        (await retention.due(now: start.add(const Duration(days: 7))))
            .single
            .bookId,
        manifest.bookId,
      );
    });

    test('a one-hour default removes after an hour', () async {
      await complete(readerManifest());
      await rules.save(
        const DownloadRules(
          removeFinished: true,
          removeAfter: Duration(hours: 1),
        ),
      );
      expect(
        await retention.due(now: start.add(const Duration(minutes: 59))),
        isEmpty,
      );
      expect(
        await retention.due(now: start.add(const Duration(hours: 1))),
        hasLength(1),
      );
    });

    test('an explicit series off overrides the default', () async {
      await complete(readerManifest());
      await rules.save(const DownloadRules(removeFinished: true));
      await retention.configure('series', false);
      expect(await retention.explicit('series'), isFalse);
      expect(await retention.enabled('series'), isFalse);
      expect(
        await retention.due(now: start.add(const Duration(days: 30))),
        isEmpty,
      );
    });

    test('a series opt-in is kept when the default is off', () async {
      await complete(readerManifest());
      await retention.configure('series', true);
      expect(
        await retention.due(now: start.add(const Duration(hours: 24))),
        hasLength(1),
      );
    });

    test('another account is never affected', () async {
      await complete(readerManifest());
      await rules.save(const DownloadRules(removeFinished: true));
      expect(
        await DownloadRetentionStore(
          database,
          'other',
        ).due(now: start.add(const Duration(days: 30))),
        isEmpty,
      );
    });
  });

  group('series dialog rules', () {
    test('show the default and save only what changed', () async {
      final actions = SeriesActions(database, 'reader-account');
      await rules.save(const DownloadRules(keepAhead: 2, removeFinished: true));
      var shown = await actions.downloadRules('series');
      expect(shown, (removeFinished: true, keepAhead: 2));
      // Confirming without a change keeps following the defaults.
      await actions.saveDownloadRules('series', shown);
      expect(await retention.explicit('series'), isNull);
      expect(
        await DownloadAheadStore(database, 'reader-account').explicit('series'),
        isNull,
      );
      // Turning both off is a series choice that survives later defaults.
      await actions.saveDownloadRules('series', (
        removeFinished: false,
        keepAhead: 0,
      ));
      expect(await retention.explicit('series'), isFalse);
      shown = await actions.downloadRules('series');
      expect(shown, (removeFinished: false, keepAhead: 0));
    });
  });
}
