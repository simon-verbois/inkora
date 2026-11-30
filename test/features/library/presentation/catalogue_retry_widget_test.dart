import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/inkora_app.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/connection/application/session_controller.dart';
import 'package:inkora/features/library/application/catalogue_providers.dart';
import 'package:inkora/features/library/data/catalogue_repository.dart';
import 'package:inkora/features/library/data/catalogue_store.dart';
import 'package:inkora/features/settings/data/ui_preferences_store.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/offline/application/offline_coordinator.dart';
import 'package:inkora/reader/application/reader_providers.dart';

import '../../../support/catalogue_fakes.dart';
import '../../../support/connection_fakes.dart';

void main() {
  testWidgets('a failed catalogue page offers Retry, which reloads it', (
    tester,
  ) async {
    final database = AppDatabase(NativeDatabase.memory());
    await tester.runAsync(
      () =>
          UiPreferencesStore(database)
              .save(const UiPreferences(setupCompleted: true)),
    );
    final repository = CatalogueRepository(
      CatalogueStore(database, savedSession.accountId),
      FakeCatalogueRemote(),
    );
    var loads = 0;
    final container = ProviderContainer(
      overrides: [
        readerRepositoryProvider.overrideWith((ref) async => null),
        downloadsProvider.overrideWith((ref) => Stream.value([])),
        databaseProvider.overrideWithValue(Future.value(database)),
        sessionStoreProvider.overrideWithValue(
          MemorySessionStore()..saved = savedSession,
        ),
        komgaClientFactoryProvider.overrideWithValue(
          (endpoint, credentials) => fixtureClient(
            endpoint,
            credentials,
            FixtureAdapter((options) => jsonResponse(userJson)),
          ),
        ),
        catalogueRepositoryProvider.overrideWith((ref) async => repository),
        catalogueFeedProvider.overrideWith((ref, query) async {
          loads++;
          throw StateError('Catalogue store unavailable');
        }),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const InkoraApp()),
    );
    await tester.pumpAndSettle();
    container.read(routerProvider).go('/catalogue/series');
    await tester.pumpAndSettle();
    expect(find.text('Catalogue unavailable'), findsOneWidget);
    final before = loads;
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(loads, greaterThan(before));
    expect(find.text('Catalogue unavailable'), findsOneWidget);
    // Unmount inside the body so retention and drift timers finish.
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump(const Duration(minutes: 1));
    repository.close();
    await tester.runAsync(database.close);
  });
}
