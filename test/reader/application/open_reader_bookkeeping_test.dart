import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/diagnostics/diagnostic_log.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/reader/application/reader_providers.dart';
import 'package:inkora/reader/data/reader_asset_store.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/data/reader_store.dart';
import 'package:inkora/reader/data/tiered_page_source.dart';

import '../../support/connection_fakes.dart';
import '../../support/reader_fakes.dart';

void main() {
  test('a failed history write is logged and never blocks opening', () async {
    final previousLog = DiagnosticLog.shared;
    final log = DiagnosticLog.shared = DiagnosticLog();
    addTearDown(() => DiagnosticLog.shared = previousLog);
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final folder = await Directory.systemTemp.createTemp('inkora-history-');
    addTearDown(() => folder.delete(recursive: true));
    final client = fixtureClient(
      savedSession.endpoint,
      savedSession.credentials,
      FixtureAdapter((_) => throw StateError('No network')),
    );
    addTearDown(client.close);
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
    addTearDown(() async {
      repository.close();
      await repository.assets.idle;
    });
    final manifest = readerManifest();
    await repository.store.saveManifest(manifest);
    await database.customStatement('DROP TABLE reading_history');
    final container = ProviderContainer(
      overrides: [
        readerRepositoryProvider.overrideWith((ref) async => repository),
      ],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(
      openReaderProvider(manifest.bookId),
      (_, _) {},
    );
    addTearDown(subscription.close);

    final opened = await container.read(
      openReaderProvider(manifest.bookId).future,
    );

    expect(opened.manifest.bookId, manifest.bookId);
    final entry = log.recentForTest.singleWhere(
      (entry) => entry.event == 'history_failed',
    );
    expect(entry.category, 'reader');
    expect(entry.fields['book'], manifest.bookId);
  });
}
