import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/widgets/inkora_widgets.dart';
import '../../../core/storage/app_database.dart' show AppDatabase;
import '../../../offline/application/offline_coordinator.dart';
import '../../../offline/data/download_ahead_store.dart';
import '../../../offline/data/download_retention_store.dart';
import '../../../offline/data/download_store.dart';
import '../../../offline/data/progress_store.dart';
import '../../../offline/domain/progress.dart';
import '../../../offline/presentation/download_book_action.dart';
import '../../connection/application/session_controller.dart';
import '../domain/catalogue_filters.dart';
import '../domain/resume_entry.dart';
import '../domain/volume_progress.dart';
import 'catalogue_providers.dart';

/// A series' download rules: remove finished downloads and keep a number of
/// unread volumes ahead downloaded.
typedef SeriesDownloadRules = ({bool removeFinished, int keepAhead});

/// Reading-status and download-rule operations bound to one account. Pages
/// resolve it before a confirmation dialog, so a confirmed operation always
/// lands in the account that was shown, never in one signed in meanwhile.
final class SeriesActions {
  SeriesActions(this.database, this.accountId);
  final AppDatabase database;
  final String accountId;

  /// Writes read/unread intents to this account's durable progress outbox
  /// in one transaction. Returns the number of queued intents.
  Future<int> mark(List<ProgressMark> marks, {required bool read}) =>
      ProgressStore(database, accountId).mark(marks, read: read);

  /// The rules in force for a series: its own, else the device defaults.
  Future<SeriesDownloadRules> downloadRules(String seriesId) async => (
    removeFinished: await DownloadRetentionStore(
      database,
      accountId,
    ).enabled(seriesId),
    keepAhead: await DownloadAheadStore(database, accountId).count(seriesId),
  );

  /// Saves only what the user changed, so a rule left as shown keeps
  /// following the device defaults instead of freezing today's value.
  Future<void> saveDownloadRules(
    String seriesId,
    SeriesDownloadRules rules,
  ) async {
    final retention = DownloadRetentionStore(database, accountId);
    final ahead = DownloadAheadStore(database, accountId);
    if (await retention.enabled(seriesId) != rules.removeFinished) {
      await retention.configure(seriesId, rules.removeFinished);
    }
    if (await ahead.count(seriesId) != rules.keepAhead) {
      await ahead.configure(seriesId, rules.keepAhead);
    }
  }
}

/// The signed-in account's [SeriesActions], or null without a ready account.
final seriesActionsProvider = FutureProvider.autoDispose<SeriesActions?>((
  ref,
) async {
  final repository = await ref.watch(catalogueRepositoryProvider.future);
  return repository == null
      ? null
      : SeriesActions(repository.store.database, repository.store.accountId);
});

/// Account of the signed-in library, captured before a confirmation dialog
/// and passed to the confirmed operation, which refuses a switched account.
Future<String?> libraryAccount(WidgetRef ref) async =>
    (await ref.read(seriesActionsProvider.future))?.accountId;

/// Catalogue mark for [volume]: its snapshot server state is the conflict
/// baseline when this device never observed the book's progress.
ProgressMark progressMark(SeriesVolume volume) => ProgressMark(
  bookId: volume.id,
  pageCount: volume.pageCount,
  server: ProgressSnapshot(
    revision: ProgressIntent.anyRevision,
    pageIndex: volume.serverStatus == ReadingStatus.unread
        ? null
        : volume.serverPage,
    completed: volume.serverStatus == ReadingStatus.completed,
    version: volume.serverModified,
  ),
);

/// Marks [volumes] read or unread for the signed-in account (or, with
/// [accountId], only while that account is still signed in). The intents are
/// written to the durable progress outbox in one transaction (the series page
/// updates immediately), then the account's replay worker is asked to send
/// them; offline, they stay queued and retry with backoff. Returns the
/// number of queued intents.
Future<int> markVolumes(
  WidgetRef ref,
  List<SeriesVolume> volumes, {
  required bool read,
  String? accountId,
}) => _markProgress(
  ref,
  [for (final volume in volumes) progressMark(volume)],
  read: read,
  accountId: accountId,
);

/// The shelf may show series artwork, but a status change targets its exact
/// resumed book. A known in-progress ebook with no page number still has
/// progress; page zero preserves that fact in the catalogue conflict baseline.
Future<int> markResumeBook(
  WidgetRef ref,
  ResumeEntry entry, {
  required String accountId,
  required bool read,
}) {
  if (!entry.item.canOpen || entry.onDeck) {
    throw StateError('Book is not an active reading position');
  }
  return _markProgress(
    ref,
    [
      ProgressMark(
        bookId: entry.item.id,
        pageCount: entry.pageCount,
        server: ProgressSnapshot(
          revision: ProgressIntent.anyRevision,
          pageIndex: entry.item.readPage ?? entry.pageIndex,
          version: entry.item.readModified,
        ),
      ),
    ],
    read: read,
    accountId: accountId,
  );
}

Future<int> _markProgress(
  WidgetRef ref,
  List<ProgressMark> marks, {
  required bool read,
  String? accountId,
}) async {
  final actions = await ref.read(seriesActionsProvider.future);
  if (actions == null) throw StateError('No account');
  if (accountId != null &&
      (actions.accountId != accountId ||
          ref.read(sessionProvider).phase != SessionPhase.ready ||
          ref.read(sessionProvider).session?.accountId != accountId)) {
    throw StateError('Reading account changed');
  }
  final queued = await actions.mark(marks, read: read);
  final coordinator = await ref.read(offlineCoordinatorProvider.future);
  // Replay only through the same account's worker; a switched account never
  // sends another account's intents.
  if (queued > 0 &&
      coordinator != null &&
      coordinator.current &&
      coordinator.store.accountId == actions.accountId) {
    unawaited(coordinator.sync.replay().catchError((Object _) {}));
  }
  return queued;
}

/// The job to resume when queueing [bookId] again: its latest job, when that
/// one is paused or failed. Otherwise a new job is queued.
DownloadJob? resumableDownload(Iterable<DownloadJob> jobs, String bookId) {
  DownloadJob? latest;
  for (final job in jobs) {
    if (job.bookId == bookId && job.state != DownloadState.cancelled) {
      latest = job;
    }
  }
  return latest?.state == DownloadState.paused ||
          latest?.state == DownloadState.failed
      ? latest
      : null;
}

/// Queues [bookIds] in order (resuming paused/failed jobs), only while the
/// download manager belongs to [accountId] when given. Returns how many were
/// queued and how many failed.
Future<({int done, int failed})> queueVolumeDownloads(
  WidgetRef ref,
  List<String> bookIds, {
  String? accountId,
}) async {
  final coordinator = await ref.read(offlineCoordinatorProvider.future);
  if (coordinator == null ||
      !coordinator.current ||
      (accountId != null && coordinator.store.accountId != accountId)) {
    throw StateError('Download manager unavailable');
  }
  var done = 0, failed = 0;
  for (final id in bookIds) {
    // The captured coordinator pins every job of the batch to one account
    // (queueBookDownload would re-resolve the coordinator per book).
    if (!coordinator.current) break;
    try {
      final job = resumableDownload(
        ref.read(downloadsProvider).asData?.value ?? const [],
        id,
      );
      if (job != null && job.accountId == coordinator.store.accountId) {
        await coordinator.downloads.resume(job.id);
      } else {
        await coordinator.enqueue(id);
      }
      done++;
    } catch (_) {
      failed++;
    }
  }
  return (done: done, failed: failed);
}

/// Queues one book (resuming its paused/failed job) and reports the result.
/// The single "queue a download, then notify" flow of cover menus and rows.
Future<void> queueDownloadAndNotify(
  BuildContext context,
  WidgetRef ref,
  String bookId,
) async {
  try {
    await queueBookDownload(
      ref,
      bookId,
      job: resumableDownload(
        ref.read(downloadsProvider).asData?.value ?? const [],
        bookId,
      ),
    );
    if (context.mounted) notifyInk(context, 'Queued');
  } catch (_) {
    if (context.mounted) {
      notifyInk(
        context,
        'Unable to queue this download. Check connection and storage quota.',
      );
    }
  }
}

/// Book ids already downloaded or waiting in the download queue.
Set<String> downloadedOrQueued(WidgetRef ref) => {
  for (final identity
      in ref.read(downloadedIdentitiesProvider).asData?.value ??
          const <String>{})
    if (identity.startsWith('book:')) identity.substring(5),
  for (final job
      in ref.read(downloadsProvider).asData?.value ?? const <DownloadJob>[])
    if (job.state != DownloadState.cancelled &&
        job.state != DownloadState.failed &&
        job.state != DownloadState.paused)
      job.bookId,
};

/// Volumes of [progress] a series download would queue.
List<String> seriesDownloadTargets(
  SeriesProgress progress,
  Set<String> skip, {
  required bool unreadOnly,
}) => [
  for (final volume in progress.volumes)
    if (volume.canDownload &&
        !skip.contains(volume.id) &&
        (!unreadOnly || !progress.of(volume.id).read))
      volume.id,
];

/// Of [volumes], those a read (or unread) mark would change.
List<SeriesVolume> markTargets(
  SeriesProgress progress,
  Iterable<SeriesVolume> volumes, {
  required bool read,
}) => [
  for (final volume in volumes)
    if (read
        ? !progress.of(volume.id).read
        : progress.of(volume.id).status != ReadingStatus.unread)
      volume,
];

/// Available unread volumes before [volume] in series order.
List<SeriesVolume> previousUnread(
  SeriesProgress progress,
  SeriesVolume volume,
) {
  final index = progress.volumes.indexWhere((v) => v.id == volume.id);
  return [
    for (final previous in progress.volumes.take(index < 0 ? 0 : index))
      if (previous.available && !progress.of(previous.id).read) previous,
  ];
}
