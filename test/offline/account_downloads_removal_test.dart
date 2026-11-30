import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/connection/application/session_controller.dart';
import 'package:inkora/offline/application/offline_coordinator.dart';
import 'package:inkora/offline/data/download_store.dart';
import 'package:inkora/reader/application/reader_providers.dart';
import 'package:inkora/reader/data/reader_asset_store.dart';

import '../support/connection_fakes.dart';
import '../support/reader_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a removed server account frees its downloads; the active one is kept',
    () async {
      final root = await Directory.systemTemp.createTemp('inkora-removal-');
      addTearDown(() => root.delete(recursive: true));
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final assets = ReaderAssetStore(
        database,
        Directory('${root.path}/cache'),
        Directory('${root.path}/downloads'),
      );
      final staging = Directory('${root.path}/staging');
      final sessions = MemorySessionStore()..saved = savedSession;
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(Future.value(database)),
          readerAssetStoreProvider.overrideWithValue(Future.value(assets)),
          downloadStagingDirectoryProvider.overrideWithValue(
            Future.value(staging),
          ),
          sessionStoreProvider.overrideWithValue(sessions),
          komgaClientFactoryProvider.overrideWithValue(
            (endpoint, credentials) => fixtureClient(
              endpoint,
              credentials,
              FixtureAdapter((_) => jsonResponse(userJson)),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final ready = Completer<void>();
      container.listen(sessionProvider, (_, next) {
        if (next.phase == SessionPhase.ready && !ready.isCompleted) {
          ready.complete();
        }
      }, fireImmediately: true);
      await ready.future;
      final active = savedSession.accountId;
      expect(container.read(sessionProvider).session?.accountId, active);
      final removed = DownloadStore(database, 'removed-account', staging);
      final kept = DownloadStore(database, active, staging);
      await removed.enqueue(readerManifest(account: 'removed-account'));
      await kept.enqueue(readerManifest(account: active));
      expect((await kept.storage()).otherAccounts, greaterThan(0));
      expect(
        await container.read(
          accountDownloadCountProvider('removed-account').future,
        ),
        1,
      );
      final remove = container.read(accountDownloadsRemoverProvider);
      await expectLater(remove(active), throwsStateError);
      expect(await remove('removed-account'), 1);
      expect(await removed.jobs(), isEmpty);
      expect(await kept.jobs(), hasLength(1));
      expect((await kept.storage()).otherAccounts, 0);
    },
  );
}
