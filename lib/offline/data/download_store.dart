import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../core/storage/app_database.dart' hide DownloadJob;
import '../../reader/data/reader_asset_store.dart';
import '../../reader/data/reader_store.dart';
import '../../reader/domain/reader_manifest.dart';
import 'download_job.dart';

// Split for size; re-exported so existing imports keep compiling.
export 'download_job.dart';
export 'downloaded_shelf_store.dart';

const defaultDownloadQuota = 2 * 1024 * 1024 * 1024;

/// Device storage used by offline reading. [downloaded] and [reserved] count
/// against the download [quota]; [cached] (reader page cache) does not.
///
/// The quota is device-wide: [downloaded] and [reserved] include every
/// account on this device, also saved or removed servers that are not active.
/// [otherAccounts] is the part of both that belongs to accounts other than
/// the store's, so callers can show it instead of silently counting it. A
/// removed server's share is freed with [DownloadStore.removeAccountDownloads].
typedef DownloadStorage = ({
  int downloaded,
  int reserved,
  int cached,
  int quota,
  int otherAccounts,
});

final class DownloadStore {
  DownloadStore(
    this.database,
    this.accountId,
    this.directory, {
    this.quota = defaultDownloadQuota,
  });
  final AppDatabase database;
  final String accountId;
  final Directory directory;
  int quota;
  bool wifiOnly = true;
  Future<void> loadSettings() async {
    final rows = await database
        .customSelect(
          'SELECT quota, wifi_only FROM offline_settings WHERE account_id = ?',
          variables: [Variable(accountId)],
        )
        .get();
    if (rows.isNotEmpty) {
      quota = rows.single.read<int>('quota');
      wifiOnly = rows.single.read<bool>('wifi_only');
    }
  }

  Future<void> configure({required int quota, required bool wifiOnly}) async {
    if (quota < await occupied()) {
      throw const FileSystemException(
        'Quota is below reserved and downloaded bytes',
      );
    }
    await database.customStatement(
      'INSERT OR REPLACE INTO offline_settings (account_id, quota, wifi_only) VALUES (?, ?, ?)',
      [accountId, quota, wifiOnly],
    );
    this.quota = quota;
    this.wifiOnly = wifiOnly;
  }

  String id(ReaderManifest manifest) => sha256
      .convert(
        utf8.encode(
          jsonEncode([manifest.accountId, manifest.bookId, manifest.revision]),
        ),
      )
      .toString();
  int pageBudget(ReaderManifest manifest, int page) =>
      manifest.pages[page].sizeBytes > 0
      ? manifest.pages[page].sizeBytes
      : maximumEncodedPageBytes;
  File file(String jobId, int page, {bool partial = false}) {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(jobId) || page < 0) {
      throw ArgumentError('Invalid staging identity');
    }
    return File(
      '${directory.path}/$jobId/$page${partial ? '.part' : '.ready'}',
    );
  }

  /// Device-wide committed and reserved download bytes, all accounts
  /// included (see [DownloadStorage]).
  Future<int> occupied() async {
    final committed = await database
        .customSelect(
          "SELECT COALESCE(SUM(byte_length), 0) AS n FROM reader_assets WHERE tier = 'download'",
        )
        .getSingle();
    final reserved = await database
        .customSelect(
          "SELECT COALESCE(SUM(reserved_bytes), 0) AS n FROM download_jobs WHERE state NOT IN ('complete', 'cancelled')",
        )
        .getSingle();
    return committed.read<int>('n') + reserved.read<int>('n');
  }

  /// Storage summary in one aggregate query (no directory scan). Download and
  /// reservation totals use the same device-wide scope as [occupied].
  Future<DownloadStorage> storage() async {
    final row = await database
        .customSelect(
          '''SELECT
        (SELECT COALESCE(SUM(byte_length), 0) FROM reader_assets WHERE tier = 'download') AS downloaded,
        (SELECT COALESCE(SUM(reserved_bytes), 0) FROM download_jobs WHERE state NOT IN ('complete', 'cancelled')) AS reserved,
        (SELECT COALESCE(SUM(byte_length), 0) FROM reader_assets WHERE tier = 'cache') AS cached,
        (SELECT COALESCE(SUM(byte_length), 0) FROM reader_assets WHERE tier = 'download' AND account_id <> ?1)
          + (SELECT COALESCE(SUM(reserved_bytes), 0) FROM download_jobs WHERE state NOT IN ('complete', 'cancelled') AND account_id <> ?1) AS other_accounts''',
          variables: [Variable(accountId)],
        )
        .getSingle();
    return (
      downloaded: row.read<int>('downloaded'),
      reserved: row.read<int>('reserved'),
      cached: row.read<int>('cached'),
      quota: quota,
      otherAccounts: row.read<int>('other_accounts'),
    );
  }

  Future<String> enqueue(ReaderManifest manifest) =>
      database.transaction(() async {
        if (manifest.accountId != accountId) {
          throw ArgumentError('Mismatched download account');
        }
        final jobId = id(manifest);
        final existing = await job(jobId);
        if (existing != null && existing.state != DownloadState.cancelled) {
          return jobId;
        }
        var reservation = 0;
        for (var i = 0; i < manifest.assetCount; i++) {
          final budget = pageBudget(manifest, i);
          if (budget > manifest.maximumAssetBytes) {
            throw const FileSystemException('Page exceeds download budget');
          }
          // Native staging, Dart staging and final promotion have separate reservations.
          reservation += budget * 3;
        }
        if (await occupied() + reservation > quota) {
          throw const FileSystemException('Download quota exceeded');
        }
        if (manifest.isDocument) {
          await ReaderStore(database, accountId).saveManifest(manifest);
        }
        await database.customInsert(
          'INSERT OR REPLACE INTO download_jobs (id, account_id, book_id, revision, manifest, state, reserved_bytes) VALUES (?, ?, ?, ?, ?, ?, ?)',
          variables: [
            Variable(jobId),
            Variable(accountId),
            Variable(manifest.bookId),
            Variable(manifest.revision),
            Variable(jsonEncode(manifest.toJson(includePositions: false))),
            const Variable('queued'),
            Variable(reservation),
          ],
          updates: {database.downloadJobs},
        );
        return jobId;
      });
  Future<DownloadJob?> job(String jobId) async {
    final rows = await database
        .customSelect(
          'SELECT * FROM download_jobs WHERE id = ? AND account_id = ?',
          variables: [Variable(jobId), Variable(accountId)],
        )
        .get();
    return rows.isEmpty ? null : DownloadJob(rows.single);
  }

  /// Queue and shelf rows for the UI. Re-run on every staged page, so the
  /// manifest blob (one entry per page) is never copied out: SQL derives the
  /// title and asset count, and [DownloadJob.manifest] is unavailable here.
  Stream<List<DownloadJob>> watch() => database
      .customSelect(
        "SELECT j.id, j.account_id, j.book_id, j.revision, j.state, j.reserved_bytes, j.attempt, j.retry_at, j.error, json_extract(j.manifest, '\$.title') AS display_title, CASE WHEN json_extract(j.manifest, '\$.documentType') IS NOT NULL THEN 1 ELSE json_array_length(j.manifest, '\$.pages') END AS asset_count, (SELECT COUNT(*) FROM download_parts p WHERE p.job_id = j.id) AS part_count FROM download_jobs j WHERE j.account_id = ? ORDER BY j.rowid",
        variables: [Variable(accountId)],
        readsFrom: {database.downloadJobs, database.downloadParts},
      )
      .watch()
      .map((rows) => rows.map(DownloadJob.new).toList())
      .distinct(_sameJobs);

  static bool _sameJobs(List<DownloadJob> a, List<DownloadJob> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Policy observation needs only queue activity, never manifests/part writes.
  /// Uses the account/state prefix of download_retention_jobs.
  Stream<bool> watchActiveWork() => database
      .customSelect(
        "SELECT EXISTS(SELECT 1 FROM download_jobs WHERE account_id = ? AND state IN ('queued', 'running', 'verifying')) AS active",
        variables: [Variable(accountId)],
        readsFrom: {database.downloadJobs},
      )
      .watchSingle()
      .map((row) => row.read<int>('active') != 0)
      .distinct();

  /// Cheap per-page interruption check: one primary-key column read.
  Future<DownloadState?> stateOf(String jobId) async {
    final rows = await database
        .customSelect(
          'SELECT state FROM download_jobs WHERE id = ? AND account_id = ?',
          variables: [Variable(jobId), Variable(accountId)],
        )
        .get();
    return rows.isEmpty
        ? null
        : DownloadState.values.byName(rows.single.read<String>('state'));
  }

  /// Earliest retry time of a queued job, or null when nothing is queued.
  Future<int?> nextQueuedAt() async {
    final row = await database
        .customSelect(
          "SELECT MIN(retry_at) AS next FROM download_jobs WHERE account_id = ? AND state = 'queued'",
          variables: [Variable(accountId)],
        )
        .getSingle();
    return row.readNullable<int>('next');
  }

  Future<List<DownloadJob>> jobs() async =>
      (await database
              .customSelect(
                'SELECT * FROM download_jobs WHERE account_id = ? ORDER BY rowid',
                variables: [Variable(accountId)],
              )
              .get())
          .map(DownloadJob.new)
          .toList();
  Future<void> state(
    String jobId,
    DownloadState state, {
    String? error,
    int attempt = 0,
    int retryAt = 0,
  }) async {
    await database.customUpdate(
      'UPDATE download_jobs SET state = ?, error = ?, attempt = ?, retry_at = ? WHERE id = ? AND account_id = ?',
      variables: [
        Variable(state.name),
        Variable(error),
        Variable(attempt),
        Variable(retryAt),
        Variable(jobId),
        Variable(accountId),
      ],
      updates: {database.downloadJobs},
    );
  }

  /// Atomically moves a queued job to running and reports whether it did.
  /// A user pause or cancel (or another claim) that already moved the row
  /// wins, so a stale queue snapshot can never resurrect it. The retry
  /// attempt count is kept for the failure backoff.
  Future<bool> claim(String jobId) async =>
      await database.customUpdate(
        "UPDATE download_jobs SET state = 'running', error = NULL, retry_at = 0 WHERE id = ? AND account_id = ? AND state = 'queued'",
        variables: [Variable(jobId), Variable(accountId)],
        updates: {database.downloadJobs},
      ) ==
      1;

  /// Claims the first queued job due at [now] (queue order) and returns its
  /// fresh row, or null when no queued job is due.
  Future<DownloadJob?> claimNext(int now) => database.transaction(() async {
    final rows = await database
        .customSelect(
          "SELECT id FROM download_jobs WHERE account_id = ? AND state = 'queued' AND retry_at <= ? ORDER BY rowid LIMIT 1",
          variables: [Variable(accountId), Variable(now)],
        )
        .get();
    if (rows.isEmpty) return null;
    final id = rows.single.read<String>('id');
    return await claim(id) ? job(id) : null;
  });

  /// Like [state], but only while the job is still in one of [from]. Returns
  /// false when a concurrent user action already moved it, which then wins.
  Future<bool> transition(
    String jobId, {
    required Set<DownloadState> from,
    required DownloadState to,
    String? error,
    int attempt = 0,
    int retryAt = 0,
  }) async {
    if (from.isEmpty) return false;
    final changed = await database.customUpdate(
      'UPDATE download_jobs SET state = ?, error = ?, attempt = ?, retry_at = ? WHERE id = ? AND account_id = ? AND state IN (${List.filled(from.length, '?').join(', ')})',
      variables: [
        Variable(to.name),
        Variable(error),
        Variable(attempt),
        Variable(retryAt),
        Variable(jobId),
        Variable(accountId),
        for (final state in from) Variable(state.name),
      ],
      updates: {database.downloadJobs},
    );
    return changed > 0;
  }

  Future<Map<int, DownloadAsset>> parts(String jobId) async {
    final saved = await job(jobId);
    if (saved == null) return {};
    final rows = await database
        .customSelect(
          'SELECT * FROM download_parts WHERE job_id = ?',
          variables: [Variable(jobId)],
        )
        .get();
    final parts = <int, DownloadAsset>{};
    for (final row in rows) {
      final page = row.read<int>('page_index');
      if (page < 0 ||
          page >= saved.manifest.assetCount ||
          row.read<String>('path') != file(jobId, page).path) {
        await forgetPart(jobId, page);
        continue;
      }
      parts[page] = DownloadAsset(
        file(jobId, page),
        row.read<String>('checksum'),
        row.read<String>('media_type'),
        row.read<int>('byte_length'),
      );
    }
    return parts;
  }

  Future<void> record(String jobId, int page, DownloadAsset asset) async {
    if (await stateOf(jobId) == null ||
        asset.file.path != file(jobId, page).path) {
      throw ArgumentError('Mismatched download part');
    }
    await database.customInsert(
      'INSERT OR REPLACE INTO download_parts (job_id, page_index, path, checksum, media_type, byte_length) VALUES (?, ?, ?, ?, ?, ?)',
      variables: [
        Variable(jobId),
        Variable(page),
        Variable(asset.file.path),
        Variable(asset.checksum),
        Variable(asset.mediaType),
        Variable(asset.byteLength),
      ],
      updates: {database.downloadParts},
    );
  }

  /// Publishes a fully transferred page file of [jobId] as a staged part:
  /// validates its signature and size budget and hashes it, checks an
  /// [expectedChecksum] reported by a native adapter, moves it to its staged
  /// path and records it. [beforeRecord] can abort (by throwing) after the
  /// move; the unrecorded file is then discarded by recovery.
  Future<DownloadAsset> publishStagedPage(
    String jobId,
    ReaderManifest manifest,
    int page,
    File source,
    String mediaType, {
    String? expectedChecksum,
    Future<void> Function()? beforeRecord,
  }) async {
    final inspected = await inspectDownloadAsset(
      source,
      mediaType,
      maximumBytes: pageBudget(manifest, page),
    );
    if (expectedChecksum != null && expectedChecksum != inspected.checksum) {
      throw const FormatException('Invalid native checksum');
    }
    final ready = await source.rename(file(jobId, page).path);
    await beforeRecord?.call();
    final asset = DownloadAsset(
      ready,
      inspected.checksum,
      mediaType,
      inspected.byteLength,
    );
    await record(jobId, page, asset);
    return asset;
  }

  Future<void> forgetPart(String jobId, int page) => database.customStatement(
    'DELETE FROM download_parts WHERE job_id = ? AND page_index = ?',
    [jobId, page],
  );
  Future<void> clean(String jobId) async {
    if (await job(jobId) == null) return;
    await database.customStatement(
      'DELETE FROM download_parts WHERE job_id = ?',
      [jobId],
    );
    final folder = file(jobId, 0).parent;
    if (await folder.exists()) await folder.delete(recursive: true);
  }

  /// Jobs of this account that still hold files or a reservation.
  Future<int> retainedJobCount() async =>
      (await database
              .customSelect(
                "SELECT COUNT(*) AS n FROM download_jobs WHERE account_id = ? AND state <> 'cancelled'",
                variables: [Variable(accountId)],
              )
              .getSingle())
          .read<int>('n');

  /// Deletes every download of this store's account: installed files (through
  /// [ReaderAssetStore.removeDownload], as a user removal does), staged pages
  /// and the job rows with their reservations. For a removed server account,
  /// whose downloads would otherwise keep consuming the device-wide quota.
  /// No scheduler may be running this account's jobs. Returns the number of
  /// removed jobs.
  Future<int> removeAccountDownloads(ReaderAssetStore assets) async {
    final removed = await jobs();
    for (final job in removed) {
      await assets.removeDownload(job.manifest);
      await clean(job.id);
    }
    await database.transaction(() async {
      await database.customUpdate(
        'DELETE FROM download_parts WHERE job_id IN (SELECT id FROM download_jobs WHERE account_id = ?)',
        variables: [Variable(accountId)],
        updates: {database.downloadParts},
        updateKind: UpdateKind.delete,
      );
      await database.customUpdate(
        'DELETE FROM download_jobs WHERE account_id = ?',
        variables: [Variable(accountId)],
        updates: {database.downloadJobs},
        updateKind: UpdateKind.delete,
      );
    });
    return removed.length;
  }

  Future<void> recover() async {
    await directory.create(recursive: true);
    for (final job in await jobs()) {
      if (job.state == DownloadState.running ||
          job.state == DownloadState.verifying) {
        await state(job.id, DownloadState.queued);
      }
      if (job.state == DownloadState.complete ||
          job.state == DownloadState.cancelled) {
        await clean(job.id);
        continue;
      }
      // Cold start checks lengths only: hashing every staged page here would
      // delay progress replay and the whole queue. The scheduler re-hashes a
      // job's recovered pages when that job runs (repairing a mismatch), and
      // installation verifies every checksum again before publication.
      final parts = await this.parts(job.id);
      for (final entry in parts.entries) {
        try {
          final asset = entry.value;
          if (await asset.file.length() != asset.byteLength ||
              asset.byteLength > pageBudget(job.manifest, entry.key) ||
              asset.byteLength > job.manifest.maximumAssetBytes) {
            throw const FormatException();
          }
        } catch (_) {
          await forgetPart(job.id, entry.key);
        }
      }
      final folder = file(job.id, 0).parent;
      if (await folder.exists()) {
        final kept = (await this.parts(job.id)).values
            .map((a) => a.file.path)
            .toSet();
        await for (final entity in folder.list(followLinks: false)) {
          if (entity is File && !kept.contains(entity.path)) {
            await entity.delete();
          }
        }
      }
    }
  }
}
