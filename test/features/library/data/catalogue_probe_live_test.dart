import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/network/http_client.dart';
import 'package:inkora/core/network/komga/komga_client.dart';
import 'package:inkora/core/network/server_endpoint.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/connection/domain/session.dart';
import 'package:inkora/features/library/data/catalogue_repository.dart';
import 'package:inkora/features/library/data/catalogue_store.dart';
import 'package:inkora/features/library/data/komga_catalogue_remote.dart';

/// Opt-in, read-only (GET) check of the catalogue probe against a real Komga:
/// `INKORA_KOMGA_CREDENTIALS=.local/komga/credentials.json flutter test ...`.
void main() {
  final credentialsFile = Platform.environment['INKORA_KOMGA_CREDENTIALS'];
  test(
    'live probe agrees with a full refresh and replaces the next one',
    () async {
      final json = jsonDecode(
        File(credentialsFile!).readAsStringSync(),
      ) as Map<String, dynamic>;
      final endpoint = ServerEndpoint(json['url'] as String);
      final dio = createHttpClient(endpoint);
      var requests = 0;
      var wireBytes = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests++;
            handler.next(options);
          },
          onResponse: (response, handler) {
            final length = int.tryParse(
              response.headers.value('content-length') ?? '',
            );
            wireBytes += length ?? 0;
            handler.next(response);
          },
        ),
      );
      final client = KomgaClient(
        endpoint,
        Credentials.basic(
          json['username'] as String,
          json['password'] as String,
        ),
        dio: dio,
      );
      final database = AppDatabase(NativeDatabase.memory());
      final store = CatalogueStore(database, 'live/probe');
      final remote = KomgaCatalogueRemote(client);
      var now = DateTime.utc(2026, 12, 5, 12);
      final repository = CatalogueRepository(store, remote, now: () => now);
      try {
        requests = 0;
        final full = Stopwatch()..start();
        await repository.refresh();
        full.stop();
        final fullRequests = requests;
        final snapshot = (await store.snapshot())!;
        final local = (await store.probe())!;
        final server = await remote.probe();
        // ignore: avoid_print
        print(
          'local   ${local.kinds} progress=${local.progress} libs=${local.libraries}\n'
          'server  ${server.kinds} progress=${server.progress} libs=${server.libraries}',
        );
        expect(local.matches(server), isTrue, reason: 'fingerprints disagree');

        now = now.add(const Duration(minutes: 20));
        requests = 0;
        final probe = Stopwatch()..start();
        await repository.refreshIfStale();
        probe.stop();
        // ignore: avoid_print
        print(
          'full refresh: $fullRequests requests in ${full.elapsedMilliseconds} ms; '
          'stale check: $requests requests in ${probe.elapsedMilliseconds} ms',
        );
        expect(
          (await store.snapshot())!.generation,
          snapshot.generation,
          reason: 'the stale check should have skipped the download',
        );
        expect(requests, lessThanOrEqualTo(8));
        expect(fullRequests, greaterThan(requests * 3));
        expect(wireBytes, greaterThan(0));
      } finally {
        repository.close();
        await database.close();
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
    skip: credentialsFile == null
        ? 'Set INKORA_KOMGA_CREDENTIALS to run the live check.'
        : false,
  );
}
