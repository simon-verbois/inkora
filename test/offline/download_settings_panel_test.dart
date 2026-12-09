import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/connection/application/session_controller.dart';
import 'package:inkora/features/library/application/cover_providers.dart';
import 'package:inkora/features/library/application/website_icon_providers.dart';
import 'package:inkora/offline/application/background_transfer.dart';
import 'package:inkora/offline/application/offline_coordinator.dart';
import 'package:inkora/offline/data/download_rules_store.dart';
import 'package:inkora/offline/data/download_scheduler.dart';
import 'package:inkora/offline/data/download_store.dart';
import 'package:inkora/offline/data/progress_store.dart';
import 'package:inkora/offline/data/progress_sync.dart';
import 'package:inkora/offline/presentation/download_settings_panel.dart';
import 'package:inkora/reader/application/reader_providers.dart';
import 'package:inkora/reader/data/mobile_data_mode_store.dart';
import 'package:inkora/reader/data/page_network_gate.dart';
import 'package:inkora/reader/data/reader_asset_store.dart';
import 'package:inkora/reader/domain/mobile_data_mode.dart';
import 'package:material_ui/material_ui.dart';

import '../support/connection_fakes.dart';
import '../support/polling.dart';
import '../support/reader_fakes.dart';
import 'progress_sync_test.dart' show FakeRemote;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root, covers, icons;
  late AppDatabase database;
  late ReaderAssetStore assets;
  late OfflineCoordinator service;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('inkora-panel-');
    covers = Directory('${root.path}/covers')..createSync();
    icons = Directory('${root.path}/icons')..createSync();
    database = AppDatabase(NativeDatabase.memory());
    await database.customSelect('SELECT 1').get();
    assets = ReaderAssetStore(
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
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          BackgroundTransfer.channel,
          (call) async => call.method == 'results' ? [] : null,
        );
  });
  tearDown(() async {
    service.close();
    await service.downloads.idle;
    await service.sync.idle;
    await assets.idle;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(BackgroundTransfer.channel, null);
    await database.close();
    await root.delete(recursive: true);
  });

  ProviderContainer containerFor({OfflineCoordinator? coordinator}) {
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(Future.value(database)),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        // Its own store: a clear's serialized work finishes outside the
        // coordinator's fixtures, which the teardown waits on.
        readerAssetStoreProvider.overrideWithValue(
          Future.value(
            ReaderAssetStore(
              database,
              Directory('${root.path}/page-cache'),
              Directory('${root.path}/downloads'),
            ),
          ),
        ),
        coverRepositoryProvider.overrideWith((ref) async => null),
        coverCacheDirectoryProvider.overrideWithValue(Future.value(covers)),
        websiteIconCacheDirectoryProvider.overrideWithValue(
          Future.value(icons),
        ),
        offlineCoordinatorProvider.overrideWith((ref) async => coordinator),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<void> pumpPanel(
    WidgetTester tester,
    ProviderContainer container,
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
    await pumpAsync(tester, turns: 8, settle: true);
  }

  Future<void> choose(WidgetTester tester, Key dropdown, String option) async {
    await tester.ensureVisible(find.byKey(dropdown));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(dropdown));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text(option).last);
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await pumpAsync(tester, turns: 4, settle: true);
  }

  testWidgets('automatic rules default to off and save device-wide choices', (
    tester,
  ) async {
    final container = containerFor(coordinator: service);
    await pumpPanel(tester, container);
    expect(find.text('Automatic rules'), findsOneWidget);
    expect(
      await tester.runAsync(DownloadRulesStore(database).load),
      const DownloadRules(),
    );

    await choose(
      tester,
      const Key('download-default-ahead'),
      'Keep the next 3 volumes offline',
    );
    await choose(tester, const Key('download-default-removal'), 'After 7 days');
    final saved = await tester.runAsync(DownloadRulesStore(database).load);
    expect(saved!.keepAhead, 3);
    expect(saved.removeFinished, isTrue);
    expect(saved.removeAfter, const Duration(days: 7));

    await choose(tester, const Key('download-default-removal'), 'Off');
    final off = await tester.runAsync(DownloadRulesStore(database).load);
    expect(off!.removeFinished, isFalse);
    expect(off.keepAhead, 3);
  });

  testWidgets('reading data on mobile networks is Limited until changed', (
    tester,
  ) async {
    final container = containerFor(coordinator: service);
    await pumpPanel(tester, container);
    expect(find.text('Reading data on mobile networks'), findsOneWidget);
    expect(find.text('Limited'), findsOneWidget);
    expect(
      await tester.runAsync(MobileDataModeStore(database).load),
      MobileDataMode.limited,
    );
    await choose(tester, const Key('reading-mobile-data'), 'Normal');
    expect(
      await tester.runAsync(MobileDataModeStore(database).load),
      MobileDataMode.normal,
    );
    expect(find.text('Normal'), findsOneWidget);
  });

  testWidgets('caches show their size and clear only after confirmation', (
    tester,
  ) async {
    File('${covers.path}/c1').writeAsBytesSync(List.filled(3 * 1024, 1));
    File('${icons.path}/s.icon').writeAsBytesSync(List.filled(1024, 1));
    final container = containerFor(coordinator: service);
    await pumpPanel(tester, container);
    expect(find.text('Caches'), findsOneWidget);
    expect(find.text('Cached pages: 0 KiB'), findsOneWidget);
    expect(find.text('Covers and site icons: 4 KiB'), findsOneWidget);

    final clear = find.byKey(const Key('clear-caches'));
    await tester.ensureVisible(clear);
    await tester.pumpAndSettle();
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.text('Clear caches?'), findsOneWidget);
    expect(
      find.textContaining(
        'This frees 4 KiB of cached pages, covers and site icons.',
      ),
      findsOneWidget,
    );
    // Cancelling leaves everything in place.
    await tester.tap(find.byKey(const Key('ink-confirm-cancel')));
    await tester.pumpAndSettle();
    expect(covers.listSync(), isNotEmpty);

    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('ink-confirm-accept')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await pumpAsync(tester, turns: 25);
    expect(covers.listSync(), isEmpty);
    expect(icons.listSync(), isEmpty);
    expect(find.text('Covers and site icons: 0 KiB'), findsOneWidget);
    expect(find.text('Caches cleared. 4 KiB freed.'), findsOneWidget);
    await pumpAsync(tester, turns: 6);
    // Nothing left: the button is disabled rather than offering a no-op.
    expect(tester.widget<OutlinedButton>(clear).onPressed, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('without an active server a neutral state links to Servers', (
    tester,
  ) async {
    final container = containerFor();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: SingleChildScrollView(child: DownloadSettingsPanel()),
          ),
        ),
        GoRoute(
          path: '/settings/servers',
          builder: (_, _) => const Scaffold(body: Text('Servers page')),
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
    await pumpAsync(tester, turns: 8, settle: true);
    expect(find.text('No active server'), findsOneWidget);
    expect(find.text('Preparing your offline shelf'), findsNothing);
    // The caches stay manageable without an account.
    expect(find.text('Caches'), findsOneWidget);
    await tester.tap(find.text('Servers and account'));
    await tester.pumpAndSettle();
    expect(find.text('Servers page'), findsOneWidget);
  });
}
