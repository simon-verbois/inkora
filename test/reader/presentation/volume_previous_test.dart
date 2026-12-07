import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/connection/application/session_controller.dart';
import 'package:inkora/features/library/application/catalogue_providers.dart';
import 'package:inkora/features/library/application/cover_providers.dart';
import 'package:inkora/features/library/data/catalogue_repository.dart';
import 'package:inkora/features/library/data/catalogue_store.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/offline/application/offline_coordinator.dart';
import 'package:inkora/reader/application/reader_providers.dart';
import 'package:inkora/reader/data/page_network_gate.dart';
import 'package:inkora/reader/data/reader_asset_store.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/data/reader_store.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/domain/volume_handoff.dart';
import 'package:inkora/reader/presentation/reader_screen.dart';
import 'package:inkora/reader/presentation/reader_viewport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/catalogue_fakes.dart';
import '../../support/connection_fakes.dart';
import '../../support/reader_fakes.dart';
import '../../support/reader_widget_support.dart';

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 40));
  }
  await settleReaderImages(tester);
}

void main() {
  testWidgets(
    'going back opens the previous volume behind a black title page',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = AppDatabase(NativeDatabase.memory());
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('inkora-previous-test-'),
      ))!;
      final store = CatalogueStore(
        db,
        'reader-account',
        applyLibraryVisibility: false,
      );
      await tester.runAsync(() async {
        await store.stage('g', [
          const CatalogueItem(
            kind: CatalogueKind.book,
            id: 'a',
            title: 'First volume',
            seriesId: 'series',
            number: 1,
          ),
          const CatalogueItem(
            kind: CatalogueKind.book,
            id: 'b',
            title: 'Second volume',
            seriesId: 'series',
            number: 2,
          ),
        ]);
        await store.publish('g', DateTime.now(), () => true);
      });
      final catalogue = CatalogueRepository(store, FakeCatalogueRemote());
      final client = fixtureClient(
        savedSession.endpoint,
        savedSession.credentials,
        FixtureAdapter((options) => jsonResponse(userJson)),
      );
      final repository = ReaderRepository(
        ReaderStore(db, 'reader-account'),
        ReaderAssetStore(
          db,
          Directory('${dir.path}/cache'),
          Directory('${dir.path}/downloads'),
        ),
        client,
        PageNetworkGate(),
        isCurrent: () => true,
      );
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(Future.value(db)),
          readerRepositoryProvider.overrideWith((ref) async => repository),
          catalogueRepositoryProvider.overrideWith((ref) async => catalogue),
          coverRepositoryProvider.overrideWith((ref) async => null),
          downloadedBooksProvider.overrideWith((ref) => Stream.value([])),
          for (final id in ['a', 'b']) ...[
            openReaderProvider(id).overrideWith(
              (ref) async => OpenReader(
                readerManifest(book: id),
                FixturePageSource(),
                ReaderLocator(0),
              ),
            ),
            readingSettingsProvider(id).overrideWith(
              (ref) => Stream.value(
                const ReadingSettings(layout: ReadingLayout.single),
              ),
            ),
          ],
        ],
      );
      final router = GoRouter(
        initialLocation: '/reader/b',
        routes: [
          GoRoute(
            name: 'reader',
            path: '/reader/:id',
            builder: (_, state) => ReaderScreen(
              bookId: state.pathParameters['id']!,
              handoff: state.extra as VolumeHandoff?,
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await _frames(tester);
      expect(find.byKey(const Key('volume-curtain')), findsNothing);

      tester.widget<ReaderViewport>(find.byType(ReaderViewport)).onStart!();
      await _frames(tester);
      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/reader/a',
      );
      expect(container.read(volumeEntriesProvider)['a'], VolumeStep.previous);
      expect(find.byKey(const Key('volume-curtain')), findsOneWidget);
      expect(find.text('First volume'), findsOneWidget);
      expect(
        tester.widget<ReaderScreen>(find.byType(ReaderScreen)).bookId,
        'a',
      );

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('volume-curtain')), findsNothing);
      expect(find.byType(ReaderViewport), findsOneWidget);

      // Nothing precedes the first volume.
      tester.widget<ReaderViewport>(find.byType(ReaderViewport)).onStart!();
      await _frames(tester);
      expect(
        router.routerDelegate.currentConfiguration.last.matchedLocation,
        '/reader/a',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(milliseconds: 20));
      router.dispose();
      repository.close();
      catalogue.close();
      client.close();
      await tester.runAsync(db.close);
      await tester.runAsync(() => dir.delete(recursive: true));
    },
  );
}
