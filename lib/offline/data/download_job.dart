import 'dart:convert';

import 'package:drift/drift.dart';

import '../../reader/domain/reader_manifest.dart';

enum DownloadState {
  queued,
  running,
  verifying,
  complete,
  paused,
  cancelled,
  failed,
}

/// Job rows expose indexed identity columns directly. The manifest JSON (one
/// entry per page) is decoded lazily, so job lists, polling and watches only
/// pay for it when a caller actually needs page data.
final class DownloadJob {
  DownloadJob(QueryRow row)
    : _title = row.readNullable<String>('display_title'),
      _assetCount = row.readNullable<int>('asset_count'),
      id = row.read<String>('id'),
      accountId = row.read<String>('account_id'),
      bookId = row.read<String>('book_id'),
      revision = row.read<String>('revision'),
      _manifestJson = row.data.containsKey('manifest')
          ? row.read<String>('manifest')
          : null,
      state = DownloadState.values.byName(row.read<String>('state')),
      reservedBytes = row.read<int>('reserved_bytes'),
      attempt = row.read<int>('attempt'),
      retryAt = row.read<int>('retry_at'),
      error = row.readNullable<String>('error'),
      partCount = row.data.containsKey('part_count')
          ? row.read<int>('part_count')
          : null;
  final String? _title;
  final int? _assetCount;
  String get title => _title ?? manifest.title;
  int get assetCount => _assetCount ?? manifest.assetCount;
  final String id, accountId, bookId, revision;
  final String? _manifestJson;

  /// The verified manifest. [DownloadStore.watch] rows omit it (they carry
  /// [title] and [assetCount] instead); read the job with
  /// [DownloadStore.job] when page data is needed.
  late final ReaderManifest manifest = ReaderManifest.fromJson(
    jsonDecode(
      _manifestJson ??
          (throw StateError('Watched download rows carry no manifest')),
    ) as Map<String, dynamic>,
  );
  final DownloadState state;
  final int reservedBytes, attempt, retryAt;
  final String? error;

  /// Staged page count; only present on [DownloadStore.watch] rows.
  final int? partCount;

  @override
  bool operator ==(Object other) =>
      other is DownloadJob &&
      other.id == id &&
      other.accountId == accountId &&
      other.revision == revision &&
      other.state == state &&
      other.reservedBytes == reservedBytes &&
      other.attempt == attempt &&
      other.retryAt == retryAt &&
      other.error == error &&
      other.partCount == partCount;

  @override
  int get hashCode => Object.hash(
    id,
    accountId,
    revision,
    state,
    reservedBytes,
    attempt,
    retryAt,
    error,
    partCount,
  );
}
