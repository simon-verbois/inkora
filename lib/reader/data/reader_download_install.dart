part of 'reader_asset_store.dart';

/// Verified publication of completed downloads (part of [ReaderAssetStore]
/// for its serialized index writes and in-flight promotion set).
extension ReaderDownloadInstall on ReaderAssetStore {
  /// Publish a completed download through this verified boundary.
  /// Incomplete/mismatched imports never make a book available as downloaded.
  Future<void> installVerifiedDownload(
    ReaderManifest manifest,
    Map<int, DownloadAsset> assets,
    CancellationSignal cancellation,
  ) async {
    if (assets.length != manifest.assetCount ||
        [for (var i = 0; i < manifest.assetCount; i++) i]
            .any((i) => !assets.containsKey(i))) {
      throw const ReaderFailure(
        FailureKind.corruptContent,
        'Download manifest is incomplete.',
      );
    }
    void check() {
      if (cancellation.isCancelled) {
        throw const ReaderFailure(
          FailureKind.cancelled,
          'Download verification cancelled.',
        );
      }
    }

    final promoted = <String>{};
    try {
      for (var page = 0; page < manifest.assetCount; page++) {
        check();
        final asset = assets[page]!;
        final inspected = await inspectDownloadAsset(
          asset.file,
          asset.mediaType,
          maximumBytes: manifest.maximumAssetBytes,
        );
        if (inspected.byteLength != asset.byteLength ||
            inspected.checksum != asset.checksum) {
          throw const ReaderFailure(
            FailureKind.corruptContent,
            'Download checksum does not match.',
          );
        }
        final key = manifest.key(page);
        final finalFile = _file('download', assetId(key), asset.checksum);
        final partial = File('${finalFile.path}.part');
        promoted.add(finalFile.path);
        promoted.add(partial.path);
        _promotions.add(finalFile.path);
        _promotions.add(partial.path);
        await finalFile.parent.create(recursive: true);
        try {
          check();
          await asset.file.copy(partial.path);
          final copied = await inspectDownloadAsset(
            partial,
            asset.mediaType,
            maximumBytes: manifest.maximumAssetBytes,
          );
          if (copied.byteLength != asset.byteLength ||
              copied.checksum != asset.checksum) {
            throw const ReaderFailure(
              FailureKind.corruptContent,
              'Copied download failed verification.',
            );
          }
          final handle = await partial.open(mode: FileMode.append);
          try {
            await handle.flush();
          } finally {
            await handle.close();
          }
          check();
          await partial.rename(finalFile.path);
        } finally {
          if (await partial.exists()) await partial.delete();
        }
      }
      check();
      final payload = manifest.isDocument
          ? await encodeReaderManifest(manifest)
          : jsonEncode(manifest.toJson());
      // File inspection/copying never holds the cache-write serialization tail.
      // Only the short publication transaction excludes index mutations.
      await _serial(
        () => database.transaction(() async {
          check();
          final accessed = DateTime.now().toUtc();
          await database.batch((batch) {
            batch.insertAllOnConflictUpdate(database.readerAssets, [
              for (var page = 0; page < manifest.assetCount; page++)
                ReaderAssetsCompanion.insert(
                  assetId: assetId(manifest.key(page)),
                  tier: 'download',
                  accountId: manifest.accountId,
                  bookId: manifest.bookId,
                  revision: manifest.revision,
                  pageIndex: page,
                  representation: manifest.key(page).representation,
                  checksum: assets[page]!.checksum,
                  mediaType: assets[page]!.mediaType,
                  byteLength: assets[page]!.byteLength,
                  lastAccess: accessed,
                ),
            ]);
            batch.insertAllOnConflictUpdate(database.readerDownloads, [
              ReaderDownloadsCompanion.insert(
                accountId: manifest.accountId,
                bookId: manifest.bookId,
                revision: manifest.revision,
              ),
            ]);
            if (manifest.documentType != 'application/epub+zip' ||
                manifest.positions.isNotEmpty) {
              batch.insertAllOnConflictUpdate(database.readerManifests, [
                ReaderManifestsCompanion.insert(
                  accountId: manifest.accountId,
                  bookId: manifest.bookId,
                  payload: payload,
                ),
              ]);
            }
          });
          check();
        }),
      );
    } finally {
      _promotions.removeAll(promoted);
    }
  }
}
