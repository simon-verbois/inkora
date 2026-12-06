import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/diagnostics/diagnostic_log.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/reader/data/ebook_bookmarks.dart';
import 'package:inkora/reader/data/reader_asset_store.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/data/reader_store.dart';
import 'package:inkora/reader/data/tiered_page_source.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/ebook_document_loader.dart';
import 'package:inkora/reader/presentation/ebook_reader_screen.dart';
import 'package:inkora/reader/presentation/reader_chrome.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/connection_fakes.dart';
import '../../support/reader_fakes.dart';

void main() {
  test('unreadable bookmarks are logged and never block opening', () async {
    final previousLog = DiagnosticLog.shared;
    final log = DiagnosticLog.shared = DiagnosticLog();
    addTearDown(() => DiagnosticLog.shared = previousLog);
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final bookmarks = EbookBookmarks(database, 'account', 'book');
    await database.customStatement(
      'INSERT INTO app_preferences (key, payload) VALUES (?, ?)',
      [bookmarks.key, '{not json'],
    );
    await expectLater(bookmarks.read(), throwsA(anything));

    expect(await readOptionalEbookBookmarks(bookmarks, 'book'), isEmpty);
    final entry = log.recentForTest.single;
    expect((entry.category, entry.event), ('reader', 'ebook_bookmarks_failed'));
    expect(entry.fields['book'], 'book');

    await database.customUpdate(
      'DELETE FROM app_preferences WHERE key = ?',
      variables: [Variable(bookmarks.key)],
    );
    expect(await readOptionalEbookBookmarks(bookmarks, 'book'), isEmpty);
    expect(log.recentForTest, hasLength(1));
  });

  testWidgets('ebook open failures are logged like raster open failures', (
    tester,
  ) async {
    final previousLog = DiagnosticLog.shared;
    final log = DiagnosticLog.shared = DiagnosticLog();
    addTearDown(() => DiagnosticLog.shared = previousLog);
    final database = AppDatabase(NativeDatabase.memory());
    final folder = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('inkora-ebook-open-'),
    ))!;
    final client = fixtureClient(
      savedSession.endpoint,
      savedSession.credentials,
      FixtureAdapter((_) => throw StateError('No network')),
    );
    final repository = ReaderRepository(
      ReaderStore(database, 'reader-account'),
      ReaderAssetStore(
        database,
        Directory('${folder.path}/cache'),
        Directory('${folder.path}/downloads'),
      ),
      client,
      PageNetworkGate(),
      isCurrent: () => true,
    );
    final base = readerManifest(book: 'missing-pdf');
    final manifest = ReaderManifest(
      accountId: base.accountId,
      bookId: base.bookId,
      revision: base.revision,
      title: base.title,
      pages: base.pages,
      documentType: 'application/pdf',
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: EbookReaderScreen(
            reader: OpenReader(
              manifest,
              FixturePageSource(),
              ReaderLocator(0),
              offline: true,
            ),
            repository: repository,
            settings: const ReadingSettings(mode: ReadingMode.ebook),
          ),
        ),
      ),
    );
    for (
      var i = 0;
      i < 20 && find.byType(ReaderErrorView).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.byType(ReaderErrorView), findsOneWidget);
    final entry = log.recentForTest.singleWhere(
      (entry) => entry.event == 'ebook_open_failed',
    );
    expect(entry.category, 'reader');
    expect(entry.fields['book'], 'missing-pdf');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      repository.close();
      await repository.assets.idle;
      client.close();
      await database.close();
      await folder.delete(recursive: true);
    });
  });
}
