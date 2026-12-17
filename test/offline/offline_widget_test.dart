import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inkora/app/icons/inkora_icons.dart';
import 'package:inkora/app/widgets/ink_surface.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/connection/application/session_controller.dart';
import 'package:inkora/features/library/application/cover_providers.dart';
import 'package:inkora/features/library/data/catalogue_store.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_metadata.dart';
import 'package:inkora/features/library/presentation/catalogue_grid.dart';
import 'package:inkora/features/library/presentation/volume_actions.dart';
import 'package:inkora/features/library/presentation/volume_browser.dart';
import 'package:inkora/features/library/presentation/volume_list_tile.dart';
import 'package:inkora/offline/application/background_transfer.dart';
import 'package:inkora/offline/application/offline_coordinator.dart';
import 'package:inkora/offline/data/download_retention_store.dart';
import 'package:inkora/offline/data/download_scheduler.dart';
import 'package:inkora/offline/data/download_store.dart';
import 'package:inkora/offline/data/progress_store.dart';
import 'package:inkora/offline/data/progress_sync.dart';
import 'package:inkora/offline/domain/progress.dart';
import 'package:inkora/offline/presentation/download_settings_panel.dart';
import 'package:inkora/offline/presentation/downloads_screen.dart';
import 'package:inkora/offline/presentation/progress_sheet.dart';
import 'package:inkora/reader/application/reader_providers.dart';
import 'package:inkora/reader/data/page_network_gate.dart';
import 'package:inkora/reader/data/reader_asset_store.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/data/reader_store.dart';
import 'package:inkora/reader/domain/page_source.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/presentation/reader_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/catalogue_fakes.dart';
import '../support/connection_fakes.dart';
import '../support/polling.dart';
import '../support/reader_fakes.dart';
import '../support/reader_widget_support.dart';
import 'progress_sync_test.dart' show FakeRemote;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late AppDatabase database;
  late OfflineCoordinator service;
  late ProviderContainer container;
  final openBooks = <String>{};
  setUp(() async {
    openBooks.clear();
    root = await Directory.systemTemp.createTemp('inkora-offline-ui-');
    database = AppDatabase(NativeDatabase.memory());
    await database.customSelect('SELECT 1').get();
    final assets = ReaderAssetStore(
      database,
      Directory('${root.path}/cache'),
      Directory('${root.path}/downloads'),
    );
    final store = DownloadStore(
      database,
      'reader-account',
      Directory('${root.path}/stage'),
    );
    final gate = PageNetworkGate();
    service = OfflineCoordinator(
      store,
      assets,
      savedSession,
      DownloadScheduler(
        store,
        assets,
        gate,
        loadManifest: (book, _) async => readerManifest(book: book),
        transfer: (_, _, _, _, _) => throw StateError('No implicit transfers'),
        isCurrent: () => true,
      ),
      ProgressSync(
        ProgressStore(database, 'reader-account'),
        FakeRemote(),
        gate,
        isCurrent: () => true,
      ),
      BackgroundTransfer(),
      () => true,
      bookInUse: openBooks.contains,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          BackgroundTransfer.channel,
          (call) async => call.method == 'results' ? [] : null,
        );
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(Future.value(database)),
        coverRepositoryProvider.overrideWith((ref) async => null),
        offlineCoordinatorProvider.overrideWith((ref) async => service),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    service.close();
    await service.downloads.idle;
    await service.sync.idle;
    await service.assets.idle;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(BackgroundTransfer.channel, null);
    await database.close();
    await root.delete(recursive: true);
  });
  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.runAsync(() async {
      await tester.tap(target);
      await Future<void>.delayed(const Duration(milliseconds: 40));
    });
    await pumpAsync(tester, turns: 6, settle: true);
  }

  testWidgets('series confirmation cannot enqueue into a different account', (
    tester,
  ) async {
    late WidgetRef captured;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (_, ref, _) {
            captured = ref;
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.runAsync(() async {
      await expectLater(
        queueVolumeDownloads(captured, [
          'reader-book',
        ], accountId: 'previous-account'),
        throwsStateError,
      );
      expect(await service.store.jobs(), isEmpty);
    });
  });

  testWidgets(
    'retention defers an open book at launch and removes it on a later resume without changing progress',
    (tester) async {
      final manifest = readerManifest();
      final retention = DownloadRetentionStore(database, manifest.accountId);
      late String id;
      await tester.runAsync(() async {
        id = await service.store.enqueue(manifest);
        await service.store.state(id, DownloadState.complete);
        await service.sync.store.observe(
          manifest.bookId,
          ProgressSnapshot(revision: manifest.revision, completed: true),
        );
        await retention.readingStateChanged(
          manifest.bookId,
          now: DateTime.now().subtract(const Duration(days: 2)),
        );
        await retention.configure('series', true);
        openBooks.add(manifest.bookId);
        await service.start();
        expect(await service.store.stateOf(id), DownloadState.complete);
      });
      openBooks.clear();
      await tester.runAsync(() async {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await pumpAsync(tester, turns: 6, settle: true);
      await tester.runAsync(() async {
        expect(await service.store.stateOf(id), DownloadState.cancelled);
        final head = await database
            .customSelect('SELECT baseline FROM progress_heads')
            .getSingle();
        expect(
          ProgressSnapshot.decode(head.read<String>('baseline')).completed,
          isTrue,
        );
      });
    },
  );

  testWidgets(
    'background engine startup preserves native ownership until resume',
    (tester) async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(BackgroundTransfer.channel, (call) async {
            calls.add(call.method);
            return call.method == 'results' ? [] : null;
          });
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      try {
        await tester.runAsync(service.start);
        expect(calls, isEmpty);
        await tester.runAsync(() async {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await pumpAsync(tester, turns: 6, settle: true);
        expect(
          calls,
          containsAllInOrder([
            'foreground',
            'results',
            'cancelAccount',
            'excludeFromBackup',
          ]),
        );
      } finally {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }
    },
  );

  testWidgets(
    'download settings show storage and network without a transfer queue',
    (tester) async {
      final id = (await tester.runAsync(
        () => service.store.enqueue(readerManifest()),
      ))!;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: DownloadSettingsPanel()),
            ),
          ),
        ),
      );
      await pumpAsync(tester, turns: 6, settle: true);
      expect(find.text('Fixture reader'), findsNothing);
      expect(find.text('Browse libraries'), findsNothing);
      expect(find.text('Pause'), findsNothing);
      expect(find.text('No downloads in the queue'), findsNothing);
      expect(find.text('Storage and network'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(DownloadSettingsPanel),
          matching: find.byType(InkSurface),
        ),
        findsNothing,
      );
      expect(find.text('Download storage quota'), findsOneWidget);
      final previous = service.store.wifiOnly;
      await tap(tester, find.byType(SwitchListTile));
      await pumpAsync(tester, turns: 6, settle: true);
      expect(service.store.wifiOnly, !previous);
      expect(
        (await tester.runAsync(() => service.store.job(id)))!.state,
        isNot(DownloadState.cancelled),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'inline transfers retain pause and cancel on the Downloads shelf',
    (tester) async {
      final id = (await tester.runAsync(
        () => service.store.enqueue(readerManifest()),
      ))!;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: DownloadsScreen()),
        ),
      );
      await pumpAsync(tester, turns: 6, settle: true);
      // A queued book shows an empty transfer bar beside its controls.
      expect(find.byKey(ValueKey('download-transfer-$id')), findsOneWidget);
      expect(find.text('Fixture reader'), findsOneWidget);
      expect(find.text('Queued'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 0);
      expect(find.byTooltip('Download logs'), findsNothing);
      expect(find.byKey(const Key('download-storage')), findsNothing);
      expect(find.text('Download storage quota'), findsNothing);
      await tap(tester, find.byTooltip('Pause'));
      await pumpAsync(tester, turns: 6, settle: true);
      expect(
        (await tester.runAsync(() => service.store.job(id)))!.state,
        DownloadState.paused,
      );
      expect(find.text('Paused'), findsOneWidget);
      expect(find.byTooltip('Resume download'), findsOneWidget);
      await tap(tester, find.byTooltip('Cancel'));
      await pumpAsync(tester, turns: 6, settle: true);
      expect(
        (await tester.runAsync(() => service.store.job(id)))!.state,
        DownloadState.cancelled,
      );
      expect(find.text('Fixture reader'), findsNothing);
      expect(find.byKey(ValueKey('download-transfer-$id')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('offline metadata filters use book and inherited series fields', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final catalogue = CatalogueStore(database, 'reader-account');
      await catalogue.stage('metadata', [
        for (final genre in ['Fantasy', 'Adventure']) ...[
          CatalogueItem(
            kind: CatalogueKind.series,
            id: genre,
            title: genre,
            metadata: CatalogueMetadata(
              genres: [genre],
              publisher: 'Fixture Publisher',
            ),
          ),
          CatalogueItem(
            kind: CatalogueKind.book,
            id: 'book-$genre',
            title: '$genre book',
            seriesId: genre,
            metadata: const CatalogueMetadata(
              mediaType: 'application/epub+zip',
            ),
          ),
        ],
      ]);
      await catalogue.publish('metadata', DateTime(2026), () => true);
      for (final genre in ['Fantasy', 'Adventure']) {
        final original = readerManifest(book: 'book-$genre');
        final manifest = ReaderManifest(
          accountId: original.accountId,
          bookId: original.bookId,
          revision: original.revision,
          title: '$genre book',
          seriesId: genre,
          documentType: 'application/epub+zip',
          pages: original.pages,
        );
        final id = await service.store.enqueue(manifest);
        await service.store.state(id, DownloadState.complete);
      }
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: DownloadsScreen()),
      ),
    );
    await pumpAsync(tester, turns: 6, settle: true);
    expect(find.text('Fantasy book'), findsOneWidget);
    expect(find.text('Adventure book'), findsOneWidget);
    // Downloads share Home's floating tools: no inline toolbar.
    expect(find.byKey(const Key('downloads-search')), findsOneWidget);
    expect(find.byKey(const Key('downloads-sort')), findsNothing);
    expect(find.byKey(const ValueKey('reading-filter-unread')), findsNothing);
    await tester.tap(find.byKey(const Key('downloads-filters')));
    await tester.pumpAndSettle();
    // Reading status and sort live in the panel; Downloaded is redundant here.
    expect(find.byKey(const ValueKey('reading-filter-unread')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('reading-filter-downloaded')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('downloads-sort')),
        matching: find.text('A–Z'),
      ),
      findsOneWidget,
    );
    expect(find.text('Show results (2)'), findsOneWidget);
    final fantasy = find.byKey(const ValueKey('filter-genres-Fantasy'));
    await tester.ensureVisible(fantasy);
    await tester.pumpAndSettle();
    await tester.tap(fantasy);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Show results (1)'), findsOneWidget);
    final apply = find.byKey(const Key('filters-apply'));
    await tester.ensureVisible(apply);
    await tester.pumpAndSettle();
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Fantasy book'), findsOneWidget);
    expect(find.text('Adventure book'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final size in [const Size(320, 640), const Size(1024, 768)]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'downloads list individual books across libraries at $size / $scale',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          ReaderManifest book(String id, String title, String library) =>
              ReaderManifest(
                accountId: 'reader-account',
                bookId: id,
                revision: 'revision',
                title: title,
                libraryId: library,
                seriesId: id.startsWith('alpha')
                    ? 'series-alpha'
                    : 'series-beta',
                pages: readerManifest().pages,
              );
          await tester.runAsync(() async {
            for (final manifest in [
              book('alpha', 'Alpha volume 1', 'manga'),
              book('alpha2', 'Alpha volume 2', 'manga'),
              book('beta', 'Beta volume 1', 'ebooks'),
            ]) {
              final id = await service.store.enqueue(manifest);
              await service.store.state(id, DownloadState.complete);
            }
            await service.store.enqueue(
              book('pending', 'Pending book', 'manga'),
            );
            final other = DownloadStore(
              database,
              'another-account',
              service.store.directory,
            );
            final id = await other.enqueue(
              readerManifest(account: 'another-account', book: 'private'),
            );
            await other.state(id, DownloadState.complete);
          });
          await tester.runAsync(() async {
            final catalogue = CatalogueStore(database, 'reader-account');
            await catalogue.stage('offline-series', [
              entry(
                'series-alpha',
                kind: CatalogueKind.series,
                title: 'Alpha Manga',
              ),
              entry(
                'series-beta',
                kind: CatalogueKind.series,
                title: 'Beta Ebook',
              ),
            ]);
            await catalogue.publish(
              'offline-series',
              DateTime.now(),
              () => true,
            );
          });
          final router = GoRouter(
            routes: [
              GoRoute(path: '/', builder: (_, _) => const DownloadsScreen()),
              GoRoute(
                path: '/downloads/series/:id',
                builder: (_, state) =>
                    DownloadsScreen(seriesId: state.pathParameters['id']),
              ),
              GoRoute(
                name: 'series-reader',
                path: '/catalogue/:kind/:id/read/:bookId',
                builder: (_, state) => Scaffold(
                  body: Text('Reader ${state.pathParameters['bookId']}'),
                ),
              ),
            ],
          );
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp.router(
                routerConfig: router,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
              ),
            ),
          );
          await pumpAsync(tester, turns: 6, settle: true);
          final scrollable = find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first;
          expect(find.byKey(const Key('download-storage')), findsNothing);
          expect(find.byKey(const Key('downloads-list')), findsOneWidget);
          expect(find.text('Pending book'), findsOneWidget);
          expect(find.text('4 books'), findsOneWidget);
          for (final title in [
            'Alpha volume 1',
            'Alpha volume 2',
            'Beta volume 1',
          ]) {
            await tester.scrollUntilVisible(
              find.text(title),
              200,
              scrollable: scrollable,
            );
            expect(find.text(title), findsOneWidget);
          }
          expect(find.text('Alpha Manga'), findsNothing);
          expect(find.text('Beta Ebook'), findsNothing);
          expect(find.byType(CatalogueGrid), findsNothing);
          final alpha = find.text('Alpha volume 1');
          await tester.scrollUntilVisible(alpha, -200, scrollable: scrollable);
          await Scrollable.ensureVisible(tester.element(alpha), alignment: .55);
          await tester.pumpAndSettle();
          await tester.tap(alpha.hitTestable());
          await pumpAsync(tester, turns: 6, settle: true);
          expect(find.text('Reader alpha'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await pumpAsync(tester, turns: 6, settle: true);
          router.dispose();
        },
      );
    }
  }

  testWidgets('download catalogue searches, sorts and confirms removal', (
    tester,
  ) async {
    final alpha = ReaderManifest(
      accountId: 'reader-account',
      bookId: 'alpha',
      revision: 'revision',
      title: 'Alpha',
      seriesId: 'series-a',
      pages: readerManifest().pages,
    );
    final beta = ReaderManifest(
      accountId: 'reader-account',
      bookId: 'beta',
      revision: 'revision',
      title: 'Beta',
      seriesId: 'series-a',
      pages: readerManifest().pages,
    );
    String? removedId;
    late String alphaId;
    await tester.runAsync(() async {
      alphaId = await service.store.enqueue(alpha);
      await service.store.state(alphaId, DownloadState.complete);
      await service.store.state(
        await service.store.enqueue(beta),
        DownloadState.complete,
      );
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: DownloadsScreen(
            seriesId: 'series-a',
            onRemoveDownload: (id) async {
              removedId = id;
              await service.store.state(id, DownloadState.cancelled);
            },
          ),
        ),
      ),
    );
    await pumpAsync(tester, turns: 6, settle: true);
    await tester.tap(find.byKey(const Key('downloads-filters')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('downloads-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Title Z–A').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('filters-apply')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('filters-apply')));
    await tester.pumpAndSettle();
    final betaPoint = tester.getTopLeft(find.text('Beta'));
    final alphaPoint = tester.getTopLeft(find.text('Alpha'));
    expect(
      betaPoint.dy < alphaPoint.dy ||
          betaPoint.dy == alphaPoint.dy && betaPoint.dx < alphaPoint.dx,
      isTrue,
    );
    if (find
        .byKey(const Key('open-search'))
        .hitTestable()
        .evaluate()
        .isNotEmpty) {
      await tester.tap(find.byKey(const Key('open-search')).hitTestable().last);
      await tester.pumpAndSettle();
    }
    await tester.enterText(find.byKey(const Key('downloads-search')), 'Alpha');
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(VolumeRow), matching: find.text('Alpha')),
      findsOneWidget,
    );
    expect(find.text('Beta'), findsNothing);
    await tester.tap(find.byTooltip('Remove download'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep download'));
    await tester.pumpAndSettle();
    expect(
      (await tester.runAsync(() => service.store.job(alphaId)))!.state,
      DownloadState.complete,
    );
    await tester.tap(find.byTooltip('Remove download'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Remove download'));
    expect(removedId, alphaId);
    expect(
      (await tester.runAsync(() => service.store.job(alphaId)))!.state,
      DownloadState.cancelled,
    );
    expect(
      find.descendant(of: find.byType(VolumeRow), matching: find.text('Alpha')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await pumpAsync(tester, turns: 6, settle: true);
  });

  testWidgets(
    'removing a volume clears every completed revision in its series',
    (tester) async {
      final ids = <String>[];
      await tester.runAsync(() async {
        for (final revision in ['old', 'new']) {
          final manifest = ReaderManifest(
            accountId: 'reader-account',
            bookId: 'alpha',
            revision: revision,
            title: 'Alpha',
            seriesId: 'series-a',
            pages: readerManifest().pages,
          );
          final id = await service.store.enqueue(manifest);
          ids.add(id);
          await service.store.state(id, DownloadState.complete);
        }
      });
      final removed = <String>[];
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: DownloadsScreen(
              seriesId: 'series-a',
              onRemoveDownload: (id) async {
                removed.add(id);
                await service.store.state(id, DownloadState.cancelled);
              },
            ),
          ),
        ),
      );
      await pumpAsync(tester, turns: 6, settle: true);
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('1 book'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove download'));
      await tester.pumpAndSettle();
      await tap(tester, find.text('Remove download'));
      expect(removed, unorderedEquals(ids));
      expect(
        await tester.runAsync(() => service.store.completedSeries().first),
        isEmpty,
      );
      expect(find.text('Alpha'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpAsync(tester, turns: 6, settle: true);
    },
  );

  testWidgets(
    'volume download shows durable states and live progress without opening the reader',
    (tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: VolumeListTile(
                item: entry('volume-book', title: 'Volume name'),
              ),
            ),
          ),
          GoRoute(
            path: '/catalogue/:kind/:id/read/:bookId',
            name: 'series-reader',
            builder: (_, state) => Scaffold(
              body: Text('Reading ${state.pathParameters['bookId']}'),
            ),
          ),
          GoRoute(
            path: '/downloads',
            builder: (_, _) => const Scaffold(body: Text('Download queue')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await pumpAsync(tester, turns: 6, settle: true);
      await tap(tester, find.byTooltip('Download volume'));
      expect(find.text('Volume name'), findsOneWidget);
      expect(find.text('Reading volume-book'), findsNothing);
      final jobs = (await tester.runAsync(service.store.jobs))!;
      expect(jobs, hasLength(1));
      expect(jobs.single.manifest.bookId, 'volume-book');
      await tester.runAsync(
        () => service.store.state(jobs.single.id, DownloadState.queued),
      );
      await pumpAsync(tester, turns: 6, settle: true);
      final action = find.byKey(const ValueKey('volume-download-volume-book'));
      double? ringValue() => tester
          .widget<CircularProgressIndicator>(
            find.descendant(
              of: action,
              matching: find.byType(CircularProgressIndicator),
            ),
          )
          .value;
      expect(ringValue(), 0);
      await tester.tap(find.byTooltip('Manage download · Queued'));
      await tester.pumpAndSettle();
      expect(find.text('Download queue'), findsOneWidget);
      expect((await tester.runAsync(service.store.jobs))!, hasLength(1));
      router.go('/');
      await tester.pumpAndSettle();

      final id = jobs.single.id;
      await tester.runAsync(
        () => service.store.state(id, DownloadState.running),
      );
      service.downloads.progress.begin(id, 4, [0]);
      await pumpAsync(tester, turns: 6, settle: true);
      expect(ringValue(), .25);
      service.downloads.progress.verified(id, 1);
      await pumpAsync(tester, turns: 6, settle: true);
      expect(ringValue(), .5);

      await tester.runAsync(
        () => service.store.state(id, DownloadState.verifying),
      );
      await pumpAsync(tester, turns: 6, settle: true);
      expect(ringValue(), 1);

      await tester.runAsync(
        () => service.store.state(id, DownloadState.failed),
      );
      await pumpAsync(tester, turns: 6, settle: true);
      expect(find.byTooltip('Retry download'), findsOneWidget);
      expect(
        find.descendant(
          of: action,
          matching: find.byIcon(InkIcons.arrowClockwise),
        ),
        findsOneWidget,
      );

      await tester.runAsync(
        () => service.store.state(id, DownloadState.complete),
      );
      await pumpAsync(tester, turns: 6, settle: true);
      expect(find.byTooltip('Remove download'), findsOneWidget);
      expect(
        find.descendant(
          of: action,
          matching: find.byIcon(InkIcons.checkCircle),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Volume name'));
      await tester.pumpAndSettle();
      expect(find.text('Reading volume-book'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await pumpAsync(tester, turns: 6, settle: true);
    },
  );

  testWidgets(
    'shared row removes all completed revisions while retaining the locator',
    (tester) async {
      final ids = <String>[];

      await tester.runAsync(() async {
        for (final revision in ['first', 'second']) {
          final id = await service.store.enqueue(
            readerManifest(book: 'volume-book', revision: revision),
          );
          ids.add(id);
          await service.store.state(id, DownloadState.complete);
        }
        await database.customStatement(
          "INSERT INTO reader_positions (account_id,book_id,revision,page_index,fraction) VALUES ('reader-account','volume-book','second',2,0.5)",
        );
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: VolumeListTile(
                item: entry('volume-book', title: 'Volume name'),
                onRemoveDownload: (id) =>
                    service.store.state(id, DownloadState.cancelled),
              ),
            ),
          ),
        ),
      );

      await pumpAsync(tester, turns: 6, settle: true);

      await tester.tap(find.byTooltip('Remove download'));
      await tester.pumpAndSettle();
      expect(find.text('Remove this download?'), findsOneWidget);

      await tap(tester, find.text('Remove download'));
      for (final id in ids) {
        expect(
          (await tester.runAsync(() => service.store.job(id)))!.state,
          DownloadState.cancelled,
        );
      }
      expect(
        (await tester.runAsync(
          () => database.select(database.readerPositions).getSingle(),
        ))!.pageIndex,
        2,
      );
      expect(find.byTooltip('Download volume'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());

      container.dispose();
      await pumpAsync(tester, turns: 6, settle: true);
    },
  );

  test(
    'coordinator removal deletes revisions while retaining reading progress',
    () async {
      final ids = <String>[];
      for (final revision in ['first', 'second']) {
        final id = await service.store.enqueue(
          readerManifest(book: 'volume-book', revision: revision),
        );
        ids.add(id);
        await service.store.state(id, DownloadState.complete);
      }
      await database.customStatement(
        "INSERT INTO reader_positions (account_id,book_id,revision,page_index,fraction) VALUES ('reader-account','volume-book','second',2,0.5)",
      );
      for (final id in ids) {
        await service.cancel(id);
        expect((await service.store.job(id))!.state, DownloadState.cancelled);
      }
      expect(
        (await database.select(database.readerPositions).getSingle()).pageIndex,
        2,
      );
    },
  );

  testWidgets('download settings retain persistent quota and Wi-Fi controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: DownloadSettingsPanel()),
          ),
        ),
      ),
    );
    await pumpAsync(tester, turns: 6, settle: true);
    expect(find.text('Storage and network'), findsOneWidget);
    final quotaSlider = find.byKey(const Key('download-quota'));
    await tester.ensureVisible(quotaSlider);
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(quotaSlider);
    // Positions over preset sizes: 1, 2 (default, position 1), 4 ... 32 GiB.
    expect(slider.divisions, 5);
    expect(slider.value, 1);
    slider.onChanged!(0);
    await tester.pump();
    expect(service.store.quota, defaultDownloadQuota);
    tester.widget<Slider>(quotaSlider).onChangeEnd!(0);
    await pumpAsync(tester, turns: 6, settle: true);
    expect(service.store.quota, 1024 * 1024 * 1024);
    await tester.ensureVisible(find.byKey(const Key('download-wifi-only')));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('download-wifi-only')));
    expect(service.store.wifiOnly, isFalse);
    final reopened = DownloadStore(
      database,
      'reader-account',
      service.store.directory,
    );
    await tester.runAsync(reopened.loadSettings);
    expect(reopened.quota, 1024 * 1024 * 1024);
    expect(reopened.wifiOnly, isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpAsync(tester, turns: 6, settle: true);
  });

  testWidgets('download settings name the storage of other servers', (
    tester,
  ) async {
    await tester.runAsync(
      () => DownloadStore(database, 'removed-account', service.store.directory)
          .enqueue(
            readerManifest(
              account: 'removed-account',
              dimensions: [PageDimensions(100, 150, sizeBytes: 1024 * 1024)],
            ),
          ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: DownloadSettingsPanel()),
          ),
        ),
      ),
    );
    await pumpAsync(tester, turns: 6, settle: true);
    expect(find.byKey(const Key('download-other-accounts')), findsOneWidget);
    expect(find.text('Including 3 MiB from other servers'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpAsync(tester, turns: 6, settle: true);
  });

  testWidgets(
    'explicit unread saves local locator and intent before dismissing the progress sheet',
    (tester) async {
      await tester.runAsync(
        () => service.sync.store.save(readerManifest(), ReaderLocator(2, .4)),
      );
      service.sync.paused = true;
      var changed = false;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => ProgressSheet(
                      manifest: readerManifest(),
                      onChanging: () => changed = true,
                    ),
                  ),
                  child: const Text('Open progress'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open progress'));
      await pumpAsync(tester, turns: 6, settle: true);
      await tap(tester, find.text('Mark unread and restart'));
      await pumpAsync(tester, turns: 6, settle: true);
      expect(changed, isTrue);
      expect(
        (await tester.runAsync(
          () =>
              ReaderStore(database, 'reader-account').locator(readerManifest()),
        ))!.pageIndex,
        0,
      );
      expect(
        (await tester.runAsync(service.sync.store.pending))!.last.operation,
        ProgressOperation.markUnread,
      );
      expect(find.text('Reading progress'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'conflict sheet exposes both candidates and applies the chosen server position',
    (tester) async {
      await tester.runAsync(() async {
        await service.sync.store.save(
          readerManifest(),
          ReaderLocator(0),
          operation: ProgressOperation.rewind,
        );
        await service.sync.store.state(
          (await service.sync.store.pending()).single,
          'conflict',
          remote: const ProgressSnapshot(
            revision: 'revision-a',
            pageIndex: 2,
            version: 'server',
          ),
        );
      });
      service.sync.paused = true;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => ProgressSheet(
                      manifest: readerManifest(),
                      onChanging: () {},
                    ),
                  ),
                  child: const Text('Open progress'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open progress'));
      await pumpAsync(tester, turns: 6, settle: true);
      expect(find.textContaining('Server: Page 3'), findsOneWidget);
      await tap(tester, find.text('Use server progress'));
      await pumpAsync(tester, turns: 6, settle: true);
      expect(await tester.runAsync(service.sync.store.pending), isEmpty);
      expect(
        (await tester.runAsync(
          () =>
              ReaderStore(database, 'reader-account').locator(readerManifest()),
        ))!.pageIndex,
        2,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'reader reset moves the viewport and ignores the disposed viewport locator',
    (tester) async {
      // This regression asserts a two-page spread, independently of the device.
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final manifest = readerManifest();
      final client = fixtureClient(
        savedSession.endpoint,
        savedSession.credentials,
        FixtureAdapter((_) => throw StateError('No implicit network')),
      );
      final repository = ReaderRepository(
        ReaderStore(database, 'reader-account'),
        service.assets,
        client,
        PageNetworkGate(),
        isCurrent: () => true,
      );
      service.sync.paused = true;
      await tester.runAsync(() async {
        await repository.store.saveManifest(manifest);
        await repository.store.saveLocator(manifest, ReaderLocator(2, .3));
      });
      for (var page = 0; page < 4; page++) {
        repository.memory.put(
          EncodedPage(
            key: manifest.key(page),
            bytes: fixtureRaster,
            mediaType: 'image/png',
          ),
        );
      }
      container.dispose();
      container = ProviderContainer(
        overrides: [
          offlineCoordinatorProvider.overrideWith((ref) async => service),
          readerRepositoryProvider.overrideWith((ref) async => repository),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: ReaderScreen(bookId: manifest.bookId)),
        ),
      );
      await pumpAsync(tester, turns: 6, settle: true);
      await settleReaderImages(tester);
      await tester.tapAt(
        Offset(20, tester.getCenter(find.byType(ReaderScreen)).dy),
      );
      await pumpAsync(tester, turns: 6, settle: true);
      expect(find.textContaining('Page 3–4/'), findsOneWidget);
      await tester.tap(find.byKey(const Key('reader-more')));
      await pumpAsync(tester, turns: 6, settle: true);
      await tester.tap(find.text('Reading progress').last);
      await pumpAsync(tester, turns: 6, settle: true);
      await tap(tester, find.text('Mark unread and restart'));
      await pumpAsync(tester, turns: 6, settle: true);
      await settleReaderImages(tester);
      expect(find.textContaining('Page 1–2/'), findsOneWidget);
      expect(
        (await tester.runAsync(() => repository.store.locator(manifest)))!
            .pageIndex,
        0,
      );
      expect(
        (await tester.runAsync(service.sync.store.pending))!.last.operation,
        ProgressOperation.markUnread,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpAsync(tester, turns: 6, settle: true);
      repository.close();
      client.close();
    },
  );
}
