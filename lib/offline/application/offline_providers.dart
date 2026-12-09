import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/diagnostics/diagnostic_log.dart';
import '../../features/connection/application/session_controller.dart';
import '../../reader/application/reader_providers.dart';
import '../data/download_rules_store.dart';
import '../data/download_scheduler.dart';
import '../data/download_store.dart';
import '../data/progress_store.dart';
import '../data/progress_sync.dart';
import '../domain/progress.dart';
import 'background_transfer.dart';
import 'native_transfer_handoff.dart';
import 'offline_coordinator.dart';

final nativeForegroundProvider = FutureProvider<void>((ref) {
  ref.watch(sessionProvider.select((s) => s.session?.accountId));
  if (appInitiallyBackgrounded()) return Future.value();
  return BackgroundTransfer().foreground();
});

final offlineCoordinatorProvider = FutureProvider<OfflineCoordinator?>((
  ref,
) async {
  final transport = ref.watch(activeConnectionTransportProvider);
  final state = ref.watch(
    sessionProvider.select((s) => (s.phase, s.session?.accountId)),
  );
  var alive = true;
  OfflineCoordinator? coordinator;
  ref.onDispose(() {
    alive = false;
    coordinator?.close();
  });
  await ref.watch(nativeForegroundProvider.future);
  if (!alive) return null;
  final bridge = BackgroundTransfer();
  if (state.$1 != SessionPhase.ready || state.$2 == null) {
    if (state.$1 != SessionPhase.restoring) {
      for (final account in await bridge.accounts()) {
        if (!alive) return null;
        await bridge.cancelAccount(account);
      }
    }
    return null;
  }
  for (final account in await bridge.accounts()) {
    if (!alive) return null;
    if (account != state.$2) await bridge.cancelAccount(account);
  }
  if (!alive) return null;
  final controller = ref.read(sessionProvider.notifier);
  final session = ref.read(sessionProvider).session!;
  final client = transport!;
  final database = await ref.watch(databaseProvider);
  final assets = await ref.watch(readerAssetStoreProvider);
  final staging = await ref.watch(downloadStagingDirectoryProvider);
  if (!alive || controller.client != client) return null;
  final store = DownloadStore(database, session.accountId, staging);
  await store.loadSettings();
  final progress = ProgressStore(database, session.accountId);
  final gate = ref.watch(pageNetworkGateProvider);
  bool current() => alive && controller.client == client;
  coordinator = OfflineCoordinator(
    store,
    assets,
    session,
    DownloadScheduler.komga(store, assets, gate, client, current),
    ProgressSync(
      progress,
      KomgaProgressRemote(client, session.accountId),
      gate,
      isCurrent: current,
    ),
    BackgroundTransfer(),
    current,
    bookInUse: (book) => ref.read(activeReadingBooksProvider).contains(book),
  );
  await coordinator.start();
  if (!current()) {
    coordinator.close();
    return null;
  }
  return coordinator;
}, retry: (_, _) => null);

/// Durable staging folder of verified pages awaiting installation.
final downloadStagingDirectoryProvider = Provider<Future<Directory>>(
  (ref) async => Directory(
    '${(await getApplicationSupportDirectory()).path}/download-staging',
  ),
);

/// Deletes every download of a removed (inactive) server account: native
/// transfers, job rows with their quota reservations, staged pages and
/// installed files, through the same removal path as a user cancel. Call it
/// after [SessionController.removeServer]; the active account is refused
/// because its coordinator may still run its jobs. Returns the job count.
final accountDownloadsRemoverProvider =
    Provider<Future<int> Function(String accountId)>(
      (ref) => (accountId) async {
        if (ref.read(sessionProvider).session?.accountId == accountId) {
          throw StateError('The active account keeps its downloads');
        }
        await BackgroundTransfer().cancelAccount(accountId);
        final database = await ref.read(databaseProvider);
        final assets = await ref.read(readerAssetStoreProvider);
        final staging = await ref.read(downloadStagingDirectoryProvider);
        final removed = await DownloadStore(
          database,
          accountId,
          staging,
        ).removeAccountDownloads(assets);
        DiagnosticLog.shared.info(
          'download',
          'account_downloads_removed',
          fields: {'jobs': removed},
        );
        return removed;
      },
    );

/// Downloads (not cancelled) still kept for [accountId], so removing a
/// server can offer to delete them with [accountDownloadsRemoverProvider].
final accountDownloadCountProvider = FutureProvider.autoDispose
    .family<int, String>((ref, accountId) async {
      final database = await ref.watch(databaseProvider);
      final staging = await ref.watch(downloadStagingDirectoryProvider);
      return DownloadStore(database, accountId, staging).retainedJobCount();
    });

final downloadsProvider = StreamProvider<List<DownloadJob>>((ref) async* {
  final coordinator = await ref.watch(offlineCoordinatorProvider.future);
  if (coordinator == null) {
    yield const [];
  } else {
    yield* coordinator.store.watch();
  }
});

/// Byte-level progress for the active transfer. The durable job remains the
/// source of truth for staged pages and offline availability.
final transferProgressProvider = StreamProvider.autoDispose
    .family<double?, String>((ref, id) async* {
      final service = await ref.watch(offlineCoordinatorProvider.future);
      if (service != null) yield* service.downloads.progress.watch(id);
    });
final downloadedBooksProvider = StreamProvider<List<DownloadedBook>>((
  ref,
) async* {
  final coordinator = await ref.watch(offlineCoordinatorProvider.future);
  if (coordinator == null) {
    yield [];
  } else {
    yield* coordinator.store.completedBooks();
  }
});

/// Identities with a completed download, for cover badges. Widgets select a
/// single `contains` result so unrelated downloads do not rebuild them.
final downloadedIdentitiesProvider = StreamProvider<Set<String>>((ref) async* {
  final coordinator = await ref.watch(offlineCoordinatorProvider.future);
  if (coordinator == null) {
    yield const <String>{};
  } else {
    yield* coordinator.store.completedIdentities();
  }
});

/// Completed downloads grouped by series (ebooks individually), with each
/// book's effective reading state and committed bytes. Re-queried only when a
/// job changes state or a book's reading classification changes.
final downloadedReadingSeriesProvider =
    StreamProvider.autoDispose<List<DownloadedSeries>>((ref) async* {
      final coordinator = await ref.watch(offlineCoordinatorProvider.future);
      if (coordinator == null) {
        yield [];
        return;
      }
      yield* coordinator.store.completedSeries(includeReadingStatus: true);
    });

/// Storage summary of the Downloads page and download settings. Recomputed
/// only when a job is added, removed or changes state: staged-page progress
/// writes do not re-run the aggregate query.
final downloadStorageProvider = FutureProvider.autoDispose<DownloadStorage?>((
  ref,
) async {
  ref.watch(
    downloadsProvider.select(
      (jobs) =>
          jobs.asData?.value
              .map((job) => '${job.id}:${job.state.name}')
              .join(',') ??
          '',
    ),
  );
  final coordinator = await ref.watch(offlineCoordinatorProvider.future);
  return coordinator?.store.storage();
});

final progressIntentsProvider = StreamProvider<List<ProgressIntent>>((
  ref,
) async* {
  final coordinator = await ref.watch(offlineCoordinatorProvider.future);
  if (coordinator != null) yield* coordinator.sync.store.watch();
});

final downloadRulesStoreProvider = Provider<Future<DownloadRulesStore>>(
  (ref) async => DownloadRulesStore(await ref.watch(databaseProvider)),
);

/// Device-wide defaults of the automatic download rules (both off until chosen).
final downloadRulesProvider = StreamProvider<DownloadRules>((ref) async* {
  yield* (await ref.watch(downloadRulesStoreProvider)).watch();
}, retry: (_, _) => null);
