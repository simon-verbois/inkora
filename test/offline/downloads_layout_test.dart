import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/widgets/ink_feedback.dart';
import 'package:inkora/app/widgets/ink_filter_bar.dart';
import 'package:inkora/core/diagnostics/diagnostic_log.dart';
import 'package:inkora/core/diagnostics/diagnostic_redactor.dart';
import 'package:inkora/core/storage/app_database.dart' hide DownloadJob;
import 'package:inkora/features/library/application/cover_providers.dart';
import 'package:inkora/features/library/data/catalogue_store.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/presentation/browse_floating_tools.dart';
import 'package:inkora/features/library/presentation/volume_browser.dart';
import 'package:inkora/offline/application/offline_coordinator.dart';
import 'package:inkora/offline/data/download_store.dart';
import 'package:inkora/offline/presentation/download_queue_card.dart';
import 'package:inkora/offline/presentation/downloads_screen.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:material_ui/material_ui.dart';

import '../support/accessibility.dart';
import '../support/catalogue_fakes.dart';
import '../support/localized_app.dart';
import '../support/reader_fakes.dart';
import 'download_summary_test.dart' show asset;

const _mib = 1024 * 1024;

typedef _Shelf = ({List<DownloadedSeries> groups, List<DownloadJob> jobs});

Future<_Shelf> _shelf(WidgetTester tester, {bool running = false}) async =>
    (await tester.runAsync(() async {
      final database = AppDatabase(NativeDatabase.memory());
      final store = DownloadStore(database, 'account', Directory('/unused'));
      final catalogue = CatalogueStore(database, 'account');
      await catalogue.stage('g', [
        entry(
          'series-a',
          kind: CatalogueKind.series,
          title: 'A considerably long series title for wrapping checks',
        ),
        entry('a1', title: 'Volume one', number: 1),
        entry('a2', title: 'Volume two', number: 2),
      ]);
      await catalogue.publish('g', DateTime(2026), () => true);
      ReaderManifest manifest(String id, {String? type}) => ReaderManifest(
        accountId: 'account',
        bookId: id,
        revision: 'r1',
        title: type == null ? 'Volume $id' : 'An ebook with a long title',
        seriesId: type == null ? 'series-a' : 'author',
        documentType: type,
        pages: readerManifest().pages,
      );
      for (final (id, type) in [
        ('a1', null),
        ('a2', null),
        ('novel', 'application/epub+zip'),
      ]) {
        await store.state(
          await store.enqueue(manifest(id, type: type)),
          DownloadState.complete,
        );
        await asset(database, '$id-0', book: id, bytes: 206 * _mib);
      }
      await store.enqueue(manifest('pending'));
      if (running) {
        await store.state(
          await store.enqueue(manifest('running')),
          DownloadState.running,
        );
      }
      await store.state(
        await store.enqueue(manifest('broken')),
        DownloadState.failed,
        error: 'Download failed. Retry when ready.',
      );
      final shelf = (
        groups: await store.completedSeries(includeReadingStatus: true).first,
        jobs: await store.watch().first,
      );
      await database.close();
      return shelf;
    }))!;

Future<void> _mount(
  WidgetTester tester,
  _Shelf shelf, {
  required Size size,
  double scale = 1,
  String locale = 'en',
  List<String>? removed,
  Stream<double?>? transferProgress,
  String initialLocation = '/',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) =>
            DownloadsScreen(onRemoveDownload: (id) async => removed?.add(id)),
      ),
      GoRoute(
        path: '/downloads/series/:id',
        builder: (_, state) =>
            DownloadsScreen(seriesId: state.pathParameters['id']),
      ),
      GoRoute(
        name: 'reader',
        path: '/reader/:id',
        builder: (_, state) =>
            Scaffold(body: Text('Reader ${state.pathParameters['id']}')),
      ),
      GoRoute(
        name: 'series-reader',
        path: '/catalogue/:kind/:id/read/:bookId',
        builder: (_, state) =>
            Scaffold(body: Text('Reader ${state.pathParameters['bookId']}')),
      ),
      GoRoute(
        path: '/settings/downloads',
        builder: (_, _) => const Scaffold(body: Text('Download settings page')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        coverRepositoryProvider.overrideWith((ref) async => null),
        offlineCoordinatorProvider.overrideWith((ref) async => null),
        downloadedReadingSeriesProvider.overrideWith(
          (ref) => Stream.value(shelf.groups),
        ),
        downloadsProvider.overrideWith((ref) => Stream.value(shelf.jobs)),
        if (transferProgress != null)
          transferProgressProvider.overrideWith(
            (ref, id) =>
                shelf.jobs.any(
                  (job) => job.id == id && job.state == DownloadState.running,
                )
                ? transferProgress
                : const Stream.empty(),
          ),
        downloadStorageProvider.overrideWith(
          (ref) async => (
            downloaded: 618 * _mib,
            reserved: 24 * _mib,
            cached: 51 * _mib,
            quota: 2048 * _mib,
            otherAccounts: 0,
          ),
        ),
      ],
      child: localizedApp(
        routerConfig: router,
        locale: AppStrings.localeFor(locale),
        textScale: scale,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder get _scrollable => find
    .descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    )
    .first;

class _ObservedShelf extends ListBase<DownloadedSeries> {
  _ObservedShelf(this.items);
  final List<DownloadedSeries> items;
  int otherReads = 0;

  @override
  int get length => items.length;
  @override
  set length(int value) => throw UnsupportedError('Read-only fixture');
  @override
  DownloadedSeries operator [](int index) {
    if (index != 0) otherReads++;
    return items[index];
  }

  @override
  void operator []=(int index, DownloadedSeries value) =>
      throw UnsupportedError('Read-only fixture');
}

void main() {
  testWidgets('download detail does not filter unrelated shelf groups', (
    tester,
  ) async {
    final shelf = await _shelf(tester);
    final parent = shelf.groups.singleWhere(
      (group) => group.item.id == 'series-a',
    );
    final groups = _ObservedShelf([
      parent,
      for (var i = 0; i < 512; i++)
        (
          item: entry('other-$i', kind: CatalogueKind.series),
          artwork: parent.artwork,
          books: parent.books,
        ),
    ]);
    await _mount(
      tester,
      (groups: groups, jobs: shelf.jobs),
      size: const Size(390, 844),
      initialLocation: '/downloads/series/series-a',
    );
    expect(find.byType(VolumeRow), findsNWidgets(2));
    expect(groups.otherReads, 0);
    await tester.tap(find.byKey(const Key('open-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'a2');
    await tester.pumpAndSettle();
    expect(find.text('Volume a2'), findsOneWidget);
    expect(find.text('Volume a1'), findsNothing);
    tester.view.physicalSize = const Size(800, 1280);
    await tester.pumpAndSettle();
    expect(groups.otherReads, 0);
  });

  for (final size in const [Size(390, 844), Size(1280, 800), Size(800, 1280)]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('downloads use one list below the filters at $size/$scale', (
        tester,
      ) async {
        final shelf = await _shelf(tester);
        final removed = <String>[];
        await _mount(tester, shelf, size: size, scale: scale, removed: removed);
        expect(find.text('642 MiB of 2 GiB used'), findsNothing);
        expect(find.text('Reserved · 24 MiB'), findsNothing);
        expect(find.text('Page cache · 51 MiB'), findsNothing);
        final list = find.byKey(const Key('downloads-list'));
        final transfers = find.descendant(
          of: list,
          matching: find.byType(DownloadTransferRow),
        );
        expect(transfers, findsNWidgets(2));
        // Shared with Home: floating tools, no pinned toolbar over the list.
        expect(find.byKey(const Key('downloads-pinned-tools')), findsNothing);
        expect(
          find.byKey(const Key('downloads-filters')).hitTestable(),
          findsOneWidget,
        );
        expect(find.text('5 books'), findsOneWidget);
        expect(find.text('Queued'), findsOneWidget);
        expect(find.text('Download failed'), findsOneWidget);
        expect(find.byTooltip('Retry download'), findsOneWidget);
        final logs = find.byTooltip('Download logs');
        expect(logs, findsOneWidget);
        expect(find.text('Download failed. Retry when ready.'), findsNothing);
        expect(
          tester.getCenter(logs).dx,
          greaterThan(tester.getCenter(find.byTooltip('Retry download')).dx),
        );
        await tester.tap(logs);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Volume broken'),
          ),
          findsOneWidget,
        );
        expect(find.text('Download failed. Retry when ready.'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        await expectAccessibilityGuidelines(tester, contrast: false);
        await tester.scrollUntilVisible(
          find.text('An ebook with a long title'),
          200,
          scrollable: _scrollable,
        );
        expect(find.text('Series'), findsNothing);
        expect(find.text('Books'), findsNothing);
        expect(find.text('Download queue'), findsNothing);
        expect(
          find.text('Ready offline · EPUB · 206 MiB · Unread'),
          findsOneWidget,
        );
        for (final id in ['novel', 'a1', 'a2']) {
          final row = find.byKey(ValueKey('download-row-book:$id'));
          await tester.scrollUntilVisible(row, 120, scrollable: _scrollable);
          final bar = find.descendant(
            of: row,
            matching: find.byType(LinearProgressIndicator),
          );
          expect(tester.widget<LinearProgressIndicator>(bar).value, 1);
          expect(find.ancestor(of: row, matching: list), findsOneWidget);
        }
        final a2 = find.byKey(const ValueKey('download-row-book:a2'));
        await tester.ensureVisible(a2);
        await tester.tap(
          find.descendant(of: a2, matching: find.byTooltip('Remove download')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ink-confirm-accept')));
        await tester.pumpAndSettle();
        expect(removed, [
          shelf.jobs.singleWhere((job) => job.bookId == 'a2').id,
        ]);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('live progress updates only the transferring book bar', (
    tester,
  ) async {
    final shelf = await _shelf(tester, running: true);
    final progress = StreamController<double?>();
    addTearDown(progress.close);
    await _mount(
      tester,
      shelf,
      size: const Size(390, 844),
      transferProgress: progress.stream,
    );
    final rows = find.descendant(
      of: find.byType(DownloadTransferRow),
      matching: find.byType(LinearProgressIndicator),
    );
    final before = tester.widgetList<LinearProgressIndicator>(rows).toList();
    expect(before.map((bar) => bar.value), [0, 0, 0]);
    progress.add(.42);
    await tester.pumpAndSettle();
    final after = tester.widgetList<LinearProgressIndicator>(rows).toList();
    expect(after.last.value, .42);
    expect(after[0], same(before[0]));
    expect(after[1], same(before[1]));
    expect(find.text('Downloading · 42 %'), findsOneWidget);
  });

  testWidgets('title search applies to transfers and offline books', (
    tester,
  ) async {
    final shelf = await _shelf(tester);
    await _mount(tester, shelf, size: const Size(1280, 800));
    await tester.tap(find.byKey(const Key('open-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'broken');
    await tester.pumpAndSettle();
    expect(find.text('Volume broken'), findsOneWidget);
    expect(find.text('Volume pending'), findsNothing);
    expect(find.text('An ebook with a long title'), findsNothing);
    expect(find.text('1 book'), findsOneWidget);
  });

  testWidgets(
    'reading status lives in the shared Filters panel and survives resize',
    (tester) async {
      final shelf = await _shelf(tester);
      await _mount(tester, shelf, size: const Size(320, 844));
      final advanced = find.byKey(const Key('downloads-filters'));
      expect(advanced.hitTestable(), findsOneWidget);
      expect(tester.getSize(advanced), const Size.square(52));
      expect(find.byKey(const Key('downloads-chips')), findsNothing);
      expect(find.byKey(const Key('reading-filter-menu')), findsNothing);
      Future<void> open() async {
        await tester.tap(advanced);
        await tester.pumpAndSettle();
      }

      await open();
      final completed = find.byKey(const ValueKey('reading-filter-completed'));
      await tester.ensureVisible(completed);
      await tester.pumpAndSettle();
      await tester.tap(completed);
      await tester.pumpAndSettle();
      final apply = find.byKey(const Key('filters-apply'));
      await tester.ensureVisible(apply);
      await tester.pumpAndSettle();
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(find.text('2 books'), findsOneWidget);
      expect(find.text('An ebook with a long title'), findsNothing);
      expect(find.text('Volume broken'), findsOneWidget);
      expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);

      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      await open();
      expect(tester.widget<InkFilterChip>(completed).selected, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  for (final locale in AppStrings.supportedLocales) {
    testWidgets('downloads fits ${locale.languageCode} at 390x844/200%', (
      tester,
    ) async {
      final shelf = await _shelf(tester);
      await _mount(
        tester,
        shelf,
        size: const Size(390, 844),
        scale: 2,
        locale: locale.languageCode,
      );
      await tester.tap(find.byKey(const Key('downloads-filters')));
      await tester.pumpAndSettle();
      for (final status in ['any', 'unread', 'inProgress', 'completed']) {
        final choice = find.byKey(ValueKey('reading-filter-$status'));
        await tester.ensureVisible(choice);
        await tester.pumpAndSettle();
        expect(choice.hitTestable(), findsOneWidget);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(
        find.byTooltip(AppStrings(locale.languageCode).text('Download logs')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(
        find.text(AppStrings(locale.languageCode).text('Close')),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('An ebook with a long title'),
        200,
        scrollable: _scrollable,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'the failure dialog lists the recorded technical details and copies them',
    (tester) async {
      final previous = DiagnosticLog.shared;
      final log = DiagnosticLog(
        redactor: DiagnosticRedactor()
          ..learnServer(Uri.parse('https://komga.example.org/')),
      );
      DiagnosticLog.shared = log;
      addTearDown(() => DiagnosticLog.shared = previous);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final shelf = await _shelf(tester);
      final failed = shelf.jobs.firstWhere(
        (j) => j.state == DownloadState.failed,
      );
      log
        ..warning(
          'download',
          'page_failed',
          fields: {
            'book': failed.bookId,
            'page': 4,
            'status': 500,
            'detail': 'GET https://komga.example.org/api/v1/books/x',
          },
        )
        ..info('download', 'page_done', fields: {'book': 'another-book'});
      await _mount(tester, shelf, size: const Size(390, 844));
      await tester.tap(find.byTooltip('Download logs'));
      await tester.pumpAndSettle();
      expect(find.text('Technical details'), findsOneWidget);
      final details = find.byKey(const Key('download-log-details'));
      expect(details, findsOneWidget);
      final text = tester.widget<SelectableText>(
        find.descendant(of: details, matching: find.byType(SelectableText)),
      );
      expect(text.data, contains('download.page_failed'));
      expect(text.data, contains('status=500'));
      expect(text.data, isNot(contains('another-book')));
      expect(text.data, isNot(contains('komga.example.org')));
      await tester.tap(find.byKey(const Key('download-log-copy')));
      // The report is formatted in a worker isolate: give it real time.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      expect(copied, contains('Book: ${failed.bookId}'));
      expect(copied, contains('status=500'));
      expect(copied, isNot(contains('komga.example.org')));
      expect(find.text('Diagnostic log copied.'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('notifications sit beside the floating tools, not over them', (
    tester,
  ) async {
    final shelf = await _shelf(tester);
    await _mount(tester, shelf, size: const Size(390, 844));
    final tools = tester.getRect(find.byType(BrowseFloatingTools));
    notifyInk(
      tester.element(find.byType(BrowseFloatingTools)),
      'Unable to save reading progress.',
    );
    await tester.pumpAndSettle();
    final toast = tester.getRect(
      find
          .descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Material),
          )
          .first,
    );
    // Beside the round actions, never over them.
    expect(toast.overlaps(tools), isFalse);
    expect(toast.right, lessThanOrEqualTo(tools.left));
    expect(toast.left, greaterThanOrEqualTo(16));
  });
}
