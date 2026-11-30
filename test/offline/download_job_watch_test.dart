import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/storage/app_database.dart' hide DownloadJob;
import 'package:inkora/offline/data/download_store.dart';
import 'package:inkora/reader/data/reader_asset_store.dart';

import '../support/reader_fakes.dart';

void main() {
  test('job watch carries part counts, skips unchanged emissions and exposes identity columns without manifests', () async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final store = DownloadStore(
      database,
      'reader-account',
      Directory('/unused'),
    );
    final id = await store.enqueue(readerManifest());
    final emissions = StreamIterator(store.watch());
    addTearDown(emissions.cancel);
    expect(await emissions.moveNext(), isTrue);
    final job = emissions.current.single;
    expect(job.bookId, 'reader-book');
    expect(job.accountId, 'reader-account');
    expect(job.partCount, 0);
    expect(job.title, 'Fixture reader');
    expect(job.assetCount, 4);
    // The per-page manifest blob never leaves the database for the list.
    expect(() => job.manifest, throwsStateError);

    await store.record(
      id,
      0,
      DownloadAsset(store.file(id, 0), 'a' * 64, 'image/png', 10),
    );
    expect(await emissions.moveNext(), isTrue);
    expect(emissions.current.single.partCount, 1);

    // Rewriting the same state wakes the query but must not reach widgets:
    // the next emission is the following real change.
    await store.state(id, DownloadState.queued);
    expect(await store.stateOf(id), DownloadState.queued);
    expect(await store.nextQueuedAt(), 0);
    await store.state(id, DownloadState.paused);
    expect(await emissions.moveNext(), isTrue);
    expect(emissions.current.single.state, DownloadState.paused);
    expect(await store.nextQueuedAt(), isNull);
    expect((await store.job(id))!.manifest.pages, hasLength(4));
  });
}
