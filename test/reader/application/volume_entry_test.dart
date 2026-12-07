import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/reader/application/reader_providers.dart';
import 'package:inkora/reader/data/reader_asset_store.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/data/reader_store.dart';
import 'package:inkora/reader/data/tiered_page_source.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/domain/volume_handoff.dart';

import '../../support/connection_fakes.dart';
import '../../support/reader_fakes.dart';

void main() {
  test(
    'a volume opens where its handoff direction says and keeps it',
    () async {
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final folder = await Directory.systemTemp.createTemp('inkora-entry-');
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
      await repository.store.saveLocator(manifest, ReaderLocator(2, .5));
      final container = ProviderContainer(
        overrides: [
          readerRepositoryProvider.overrideWith((ref) async => repository),
        ],
      );
      addTearDown(container.dispose);
      final id = manifest.bookId;

      Future<ReaderLocator> open() async {
        final subscription = container.listen(
          openReaderProvider(id),
          (_, _) {},
        );
        final opened = await container.read(openReaderProvider(id).future);
        subscription.close();
        container.invalidate(openReaderProvider(id));
        await Future<void>.delayed(Duration.zero);
        return opened.locator;
      }

      expect((await open()).pageIndex, 2, reason: 'plain open resumes');
      container.read(volumeEntriesProvider)[id] = VolumeStep.previous;
      final back = await open();
      expect((back.pageIndex, back.fraction), (3, 1.0));
      expect(container.read(volumeEntriesProvider), isEmpty);
      expect(
        (await open()).pageIndex,
        3,
        reason: 'the entry is stored, so a later open resumes it',
      );
      container.read(volumeEntriesProvider)[id] = VolumeStep.next;
      final forward = await open();
      expect((forward.pageIndex, forward.fraction), (0, 0.0));
      expect(
        (await open()).pageIndex,
        0,
        reason: 'a volume left on its first page resumes there',
      );
    },
  );

  test('entry positions', () {
    expect(VolumeStep.next.entry(10).pageIndex, 0);
    expect(VolumeStep.previous.entry(10).pageIndex, 9);
    expect(VolumeStep.previous.entry(0).pageIndex, 0);
  });
}
