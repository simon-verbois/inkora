import 'dart:io';

import 'package:dio/dio.dart';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/network/server_endpoint.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/core/storage/directory_usage.dart';
import 'package:inkora/features/library/application/cover_providers.dart';
import 'package:inkora/features/library/application/website_icon_providers.dart';
import 'package:inkora/features/library/data/cover_repository.dart';
import 'package:inkora/offline/application/cache_storage.dart';
import 'package:inkora/offline/domain/download_quota_stops.dart';
import 'package:inkora/reader/application/reader_providers.dart';
import 'package:inkora/reader/data/page_network_gate.dart';
import 'package:inkora/reader/data/reader_asset_store.dart';
import 'package:inkora/reader/domain/page_source.dart';

import '../support/connection_fakes.dart';
import '../support/reader_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('download quota stops', () {
    const gib = 1024 * 1024 * 1024;
    test('offer 1 to 32 GiB presets', () {
      expect(downloadQuotaStops(2 * gib), [
        for (final value in [1, 2, 4, 8, 16, 32]) value * gib,
      ]);
    });
    test('keep a saved custom or larger quota selectable', () {
      expect(downloadQuotaStops(768 * 1024 * 1024), [
        768 * 1024 * 1024,
        for (final value in [1, 2, 4, 8, 16, 32]) value * gib,
      ]);
      expect(downloadQuotaStops(40 * gib).last, 40 * gib);
      expect(downloadQuotaStops(40 * gib), hasLength(7));
    });
    test('a preset is not duplicated', () {
      expect(downloadQuotaStops(8 * gib), hasLength(6));
    });
  });

  group('directory usage', () {
    late Directory root;
    setUp(() async {
      root = await Directory.systemTemp.createTemp('inkora-usage-');
    });
    tearDown(() => root.delete(recursive: true));

    test('counts nested files and tolerates a missing directory', () async {
      File('${root.path}/a').writeAsBytesSync(List.filled(100, 1));
      Directory('${root.path}/inner').createSync();
      File('${root.path}/inner/b').writeAsBytesSync(List.filled(50, 1));
      expect(await directoryBytes(root.path), 150);
      expect(await directoryBytes('${root.path}/missing'), 0);
    });

    test('clearing frees files and folders but keeps the directory', () async {
      File('${root.path}/a').writeAsBytesSync(List.filled(100, 1));
      Directory('${root.path}/inner').createSync();
      File('${root.path}/inner/b').writeAsBytesSync(List.filled(50, 1));
      expect(await clearDirectory(root.path), 150);
      expect(root.existsSync(), isTrue);
      expect(root.listSync(), isEmpty);
      expect(await clearDirectory('${root.path}/missing'), 0);
    });
  });

  group('clearing caches', () {
    late Directory root;
    late AppDatabase database;
    late ReaderAssetStore assets;
    late ProviderContainer container;
    late Directory covers, icons;
    final hex = 'a' * 64;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('inkora-caches-');
      database = AppDatabase(NativeDatabase.memory());
      assets = ReaderAssetStore(
        database,
        Directory('${root.path}/cache'),
        Directory('${root.path}/downloads'),
      );
      covers = Directory('${root.path}/covers')..createSync();
      icons = Directory('${root.path}/icons')..createSync();
      container = ProviderContainer(
        overrides: [
          readerAssetStoreProvider.overrideWithValue(Future.value(assets)),
          coverCacheDirectoryProvider.overrideWithValue(Future.value(covers)),
          websiteIconCacheDirectoryProvider.overrideWithValue(
            Future.value(icons),
          ),
        ],
      );
    });
    tearDown(() async {
      container.dispose();
      await assets.idle;
      await database.close();
      await root.delete(recursive: true);
    });

    test(
      'empties pages, covers and icons; keeps downloads and progress',
      () async {
        final manifest = readerManifest(count: 3);
        for (var page = 0; page < 3; page++) {
          await assets.cache(
            EncodedPage(
              key: manifest.key(page),
              bytes: fixtureRaster,
              mediaType: 'image/png',
            ),
          );
        }
        // A download-tier asset, as installed by a finished download.
        final downloaded = File('${root.path}/downloads/$hex-$hex')
          ..createSync(recursive: true)
          ..writeAsBytesSync(fixtureRaster);
        await database.customStatement(
          "INSERT INTO reader_assets (asset_id, tier, account_id, book_id, revision, page_index, representation, checksum, media_type, byte_length, last_access) VALUES (?, 'download', 'reader-account', 'kept', 'r', 0, 'original', ?, 'image/png', ?, '2030-01-01T00:00:00Z')",
          [hex, hex, fixtureRaster.length],
        );
        await database.customStatement(
          "INSERT INTO reader_positions (account_id,book_id,revision,page_index,fraction) VALUES ('reader-account','kept','r',2,0.5)",
        );
        File('${covers.path}/c1').writeAsBytesSync(List.filled(2000, 1));
        File('${icons.path}/site.icon').writeAsBytesSync(List.filled(500, 1));

        final before = await container.read(cacheUsageProvider.future);
        expect(before.pages, fixtureRaster.length * 3);
        expect(before.covers, 2500);

        final freed = await clearAppCaches(container);
        expect(freed, before.pages + before.covers);

        final after = await container.read(cacheUsageProvider.future);
        expect(after, (pages: 0, covers: 0));
        expect(downloaded.existsSync(), isTrue);
        final download = await database
            .customSelect(
              "SELECT COUNT(*) AS n FROM reader_assets WHERE tier = 'download'",
            )
            .getSingle();
        expect(download.read<int>('n'), 1);
        expect(
          (await database.select(database.readerPositions).getSingle())
              .pageIndex,
          2,
        );
      },
    );

    test('an empty cache frees nothing and does not fail', () async {
      expect(await clearAppCaches(container), 0);
    });
  });

  test(
    'cover repository clears its disk and memory and keeps working',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'inkora-cover-clear-',
      );
      final adapter = FixtureAdapter(
        (_) => ResponseBody.fromBytes(
          fixtureRaster,
          200,
          headers: {
            'content-type': ['image/png'],
          },
        ),
      );
      final client = fixtureClient(
        ServerEndpoint('https://example.test'),
        savedSession.credentials,
        adapter,
      );
      final repository = CoverRepository(
        client,
        PageNetworkGate(),
        directory,
        'account',
      );
      addTearDown(() async {
        repository.close();
        client.close();
        await repository.flush();
        await directory.delete(recursive: true);
      });
      const key = (kind: 'book', id: 'one', modified: 0);
      await repository.load(key, CancellationController());
      await repository.flush();
      expect(await directoryBytes(directory.path), greaterThan(0));
      final generation = repository.generation;
      expect(await repository.clearDisk(), greaterThan(0));
      expect(await directoryBytes(directory.path), 0);
      expect(repository.peek(key), isNull);
      expect(repository.generation, isNot(generation));
      expect(
        await repository.load(key, CancellationController()),
        fixtureRaster,
      );
      await repository.flush();
      expect(await directoryBytes(directory.path), greaterThan(0));
    },
  );
}
