import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../core/diagnostics/diagnostic_log.dart';
import '../../core/network/komga/komga_client.dart';
import '../../core/network/server_endpoint.dart';
import '../data/download_store.dart';
import 'background_transfer.dart';

/// Whether the engine started without a resumed app (an iOS background wake
/// or a background process): native transfers may still own the queue.
bool appInitiallyBackgrounded() {
  final state = WidgetsBinding.instance.lifecycleState;
  return state != null && state != AppLifecycleState.resumed;
}

/// Native transfer tasks for the missing pages of queued jobs (at most
/// [limit]), handed to URLSession/JobScheduler while the app is suspended.
/// Native adapters only stage `.native` files; Dart revalidates them.
Future<List<Map<String, Object?>>> nativeHandoffTasks(
  DownloadStore store,
  ServerEndpoint endpoint, {
  int limit = 128,
}) async {
  final tasks = <Map<String, Object?>>[];
  for (final job in await store.jobs()) {
    if (job.state != DownloadState.queued) continue;
    final parts = await store.parts(job.id);
    for (var page = 0; page < job.manifest.assetCount; page++) {
      if (parts.containsKey(page)) continue;
      tasks.add({
        'id': '${job.id}-$page',
        'account': store.accountId,
        'job': job.id,
        'page': page,
        'path': '${store.file(job.id, page).path}.native',
        'maximumBytes': store.pageBudget(job.manifest, page),
        'url': KomgaClient.transferUri(
          endpoint,
          job.manifest.bookId,
          page,
          original: job.manifest.isDocument,
        ).toString(),
      });
      if (tasks.length == limit) break;
    }
    if (tasks.length == limit) break;
  }
  return tasks;
}

/// Imports staged native results of this [store]'s account: revalidates
/// identity, length and checksum before publication, acknowledges every
/// result and logs rejected ones (the foreground run restarts those pages).
Future<void> importNativeResults(
  BackgroundTransfer background,
  DownloadStore store,
  bool Function() current,
) async {
  for (final result in await background.results()) {
    if (!current()) return;
    // An inactive account's native queue must never be imported into this one.
    if (result['account'] != store.accountId) continue;
    final id = result['id'] as String;
    final job = await store.job(result['job'] as String);
    try {
      if (job == null ||
          job.state == DownloadState.cancelled ||
          job.state == DownloadState.complete) {
        continue;
      }
      if (result['state'] != 'complete') {
        continue; // Foreground retry uses sanitized Dart errors.
      }
      final page = result['page'] as int;
      job.manifest.key(page);
      final path = '${store.file(job.id, page).path}.native';
      if (result['path'] != path) {
        throw const FormatException('Invalid native output');
      }
      final file = File(path);
      final length = await file.length();
      final expected = job.manifest.pages[page].sizeBytes;
      if (length < 1 ||
          length > store.pageBudget(job.manifest, page) ||
          (expected > 0 && length != expected) ||
          length != result['byteLength']) {
        throw const FormatException('Invalid native length');
      }
      if (!current()) return;
      await store.publishStagedPage(
        job.id,
        job.manifest,
        page,
        file,
        result['mediaType'] as String,
        expectedChecksum: result['checksum'] as String?,
      );
    } catch (error) {
      // Invalid stages are never published; foreground restarts the asset.
      DiagnosticLog.shared.warning(
        'download',
        'native_result_rejected',
        fields: {'job': job?.id.substring(0, 10), 'page': result['page']},
        error: error,
      );
    } finally {
      await background.acknowledge(id);
    }
  }
}
