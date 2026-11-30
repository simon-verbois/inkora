import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/storage/app_database.dart' show AppDatabase;
import 'package:inkora/features/library/application/series_actions.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_filters.dart';
import 'package:inkora/features/library/domain/catalogue_metadata.dart';
import 'package:inkora/features/library/domain/volume_progress.dart';
import 'package:inkora/offline/data/download_store.dart';

import '../../../support/connection_fakes.dart';
import '../../../support/ui_harness.dart';

const _epub = 'application/epub+zip';

SeriesVolume _volume(
  String id, {
  int pages = 10,
  String mediaType = '',
  bool available = true,
}) => SeriesVolume(
  id: id,
  seriesId: 'series',
  title: id,
  pageCount: pages,
  mediaType: mediaType,
  available: available,
);

void main() {
  group('download eligibility', () {
    test('ebooks without pages qualify; raster books need pages', () {
      expect(_volume('raster').canDownload, isTrue);
      expect(_volume('empty', pages: 0).canDownload, isFalse);
      expect(_volume('epub', pages: 0, mediaType: _epub).canDownload, isTrue);
      expect(
        _volume('gone', available: false, mediaType: _epub).canDownload,
        isFalse,
      );
      const book = CatalogueItem(
        kind: CatalogueKind.book,
        id: 'epub',
        title: 'Epub',
        metadata: CatalogueMetadata(mediaType: _epub),
      );
      expect(book.canDownload, isTrue);
      expect(
        const CatalogueItem(
          kind: CatalogueKind.book,
          id: 'raster',
          title: 'Raster',
        ).canDownload,
        isFalse,
      );
      expect(
        const CatalogueItem(
          kind: CatalogueKind.series,
          id: 'series',
          title: 'Series',
          pageCount: 10,
        ).canDownload,
        isFalse,
      );
    });

    test('series targets use the same rule', () {
      final volumes = [
        _volume('raster'),
        _volume('empty', pages: 0),
        _volume('epub', pages: 0, mediaType: _epub),
        _volume('read'),
        _volume('queued'),
      ];
      final progress = SeriesProgress(volumes, {
        'read': const VolumeProgress(status: ReadingStatus.completed),
      });
      expect(seriesDownloadTargets(progress, {'queued'}, unreadOnly: false), [
        'raster',
        'epub',
        'read',
      ]);
      expect(seriesDownloadTargets(progress, {'queued'}, unreadOnly: true), [
        'raster',
        'epub',
      ]);
    });
  });

  test('mark targets skip unchanged volumes; previous stops before', () {
    final volumes = [
      _volume('1'),
      _volume('2'),
      _volume('3', available: false),
      _volume('4'),
    ];
    final progress = SeriesProgress(volumes, {
      '2': const VolumeProgress(status: ReadingStatus.completed),
      '4': const VolumeProgress(status: ReadingStatus.inProgress),
    });
    expect(
      [for (final v in markTargets(progress, volumes, read: true)) v.id],
      ['1', '3', '4'],
    );
    expect(
      [for (final v in markTargets(progress, volumes, read: false)) v.id],
      ['2', '4'],
    );
    expect([for (final v in previousUnread(progress, volumes[3])) v.id], ['1']);
    expect(previousUnread(progress, volumes.first), isEmpty);
  });

  test('a repeated download resumes only the latest paused or failed job', () {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    DownloadJob job(String id, String book, String state) => DownloadJob(
      QueryRow({
        'id': id,
        'account_id': 'account',
        'book_id': book,
        'revision': 'r',
        'display_title': book,
        'asset_count': 1,
        'state': state,
        'reserved_bytes': 0,
        'attempt': 0,
        'retry_at': 0,
        'error': null,
      }, database),
    );
    final jobs = [
      job('old', 'a', 'failed'),
      job('done', 'a', 'complete'),
      job('paused', 'b', 'paused'),
      job('cancelled', 'b', 'cancelled'),
    ];
    // A later completed copy wins over an older failure: queue a new job.
    expect(resumableDownload(jobs, 'a'), isNull);
    // Cancelled jobs are ignored.
    expect(resumableDownload(jobs, 'b')?.id, 'paused');
    expect(resumableDownload(jobs, 'c'), isNull);
  });

  testWidgets('a mark confirmed for a switched account writes nothing', (
    tester,
  ) async {
    final harness = await UiHarness.create(tester, refreshCatalogue: false);
    addTearDown(() => harness.close(tester));
    late WidgetRef ref;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: harness.container,
        child: Consumer(
          builder: (_, widgetRef, _) {
            ref = widgetRef;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    final account = await tester.runAsync(() => libraryAccount(ref));
    expect(account, savedSession.accountId);
    await tester.runAsync(
      () => expectLater(
        markVolumes(
          ref,
          [_volume('book-a')],
          read: true,
          accountId: 'previous-account',
        ),
        throwsStateError,
      ),
    );
    expect(
      (await tester.runAsync(
        () => harness.database.select(harness.database.progressEvents).get(),
      ))!,
      isEmpty,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
