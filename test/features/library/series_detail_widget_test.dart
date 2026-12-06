import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/icons/inkora_icons.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/app/widgets/ink_screen_header.dart';
import 'package:inkora/features/library/application/catalogue_providers.dart';
import 'package:inkora/features/library/data/cover_repository.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_filters.dart';
import 'package:inkora/features/library/domain/catalogue_metadata.dart';
import 'package:inkora/features/library/domain/resume_entry.dart';
import 'package:inkora/features/library/presentation/book_cover.dart';
import 'package:inkora/features/library/presentation/book_detail_screen.dart';
import 'package:inkora/features/library/presentation/catalogue_screen.dart';
import 'package:inkora/features/library/presentation/series_detail_screen.dart';
import 'package:inkora/features/library/presentation/series_header.dart';
import 'package:inkora/features/library/presentation/volume_browser.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/offline/data/progress_store.dart';
import 'package:inkora/offline/domain/progress.dart';
import 'package:inkora/reader/presentation/reader_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/catalogue_fakes.dart';
import '../../support/connection_fakes.dart';
import '../../support/polling.dart';
import '../../support/ui_harness.dart';
import '../../support/volume_tools.dart';

/// Series with [volumes] numbered volumes: the first [read] are read and
/// volume [current] (1-based) is in progress at zero-based page 10.
Future<void> seedSeries(
  UiHarness harness,
  WidgetTester tester, {
  int volumes = 6,
  int read = 2,
  int? current = 3,
  String status = 'ONGOING',
  String readingDirection = '',
  bool ebooks = false,
  int summaryRepeats = 14,
  String generation = 'series-page',
  List<CatalogueLink> links = const [],
}) => tester.runAsync(() async {
  await harness.repository.store.stage(generation, [
    const CatalogueItem(
      kind: CatalogueKind.library,
      id: 'library-a',
      title: 'Manga shelf',
    ),
    CatalogueItem(
      kind: CatalogueKind.series,
      id: 'series-a',
      title: 'Moonlit District',
      libraryId: 'library-a',
      itemCount: volumes,
      summary: List.filled(
        summaryRepeats,
        'Lanterns, alleys and quiet detectives under a pale moon.',
      ).join(' '),
      metadata: CatalogueMetadata(
        links: links,
        status: status,
        readingDirection: readingDirection,
        publisher: 'Fixture Press',
        genres: const ['Mystery', 'Drama'],
        authors: const [
          CatalogueAuthor('Writer Name', 'writer'),
          CatalogueAuthor('Artist Name', 'penciller'),
        ],
        releaseDate: '2019-04-01',
        language: 'en',
      ),
    ),
    for (var i = 1; i <= volumes; i++)
      CatalogueItem(
        kind: CatalogueKind.book,
        id: 'v$i',
        title: 'Moonlit District ${i.toString().padLeft(2, '0')}',
        seriesId: 'series-a',
        libraryId: 'library-a',
        number: i.toDouble(),
        pageCount: ebooks ? 0 : 30,
        summary: ebooks ? 'Synopsis for ebook $i.' : '',
        metadata: CatalogueMetadata(
          mediaType: ebooks ? 'application/epub+zip' : '',
        ),
        readingStatus: i <= read
            ? ReadingStatus.completed
            : i == current
            ? ReadingStatus.inProgress
            : ReadingStatus.unread,
        readPage: i == current ? 10 : (i <= read ? 29 : null),
        readModified: i <= read || i == current ? 'v$i-server' : null,
      ),
  ]);
  await harness.repository.store.publish(
    generation,
    DateTime.now(),
    () => true,
  );
});

Future<UiHarness> openSeries(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
  String locale = 'en',
  int volumes = 6,
  int read = 2,
  int? current = 3,
  String status = 'ONGOING',
  String readingDirection = '',
  bool ebooks = false,
  int summaryRepeats = 14,
  List<ResumeEntry> resumeEntries = const [],
  CoverRepository? covers,
  Key? captureKey,
  AppAppearance appearance = AppAppearance.system,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = await UiHarness.create(
    tester,
    preferences: UiPreferences(locale: locale, appearance: appearance),
    resumeEntries: resumeEntries,
    refreshCatalogue: false,
    covers: covers,
  );
  addTearDown(() => harness.close(tester));
  await seedSeries(
    harness,
    tester,
    volumes: volumes,
    read: read,
    current: current,
    status: status,
    readingDirection: readingDirection,
    ebooks: ebooks,
    summaryRepeats: summaryRepeats,
  );
  await harness.mount(tester, textScale: textScale, captureKey: captureKey);
  unawaited(
    harness.container.read(routerProvider).push('/catalogue/series/series-a'),
  );
  await tester.pumpAndSettle();
  return harness;
}

Future<void> showVolumeList(WidgetTester tester) async {
  final tools = tester.widget<VolumeFloatingTools>(
    find.byType(VolumeFloatingTools),
  );
  if (tools.controller.grid) {
    await tapVolumeOption(tester, 'volume-view');
    await tester.pumpAndSettle();
  }
}

Finder mainScroll() => find
    .descendant(
      of: find.byKey(const ValueKey('series-series-a')),
      matching: find.byType(Scrollable),
    )
    .first;

/// Scrolls [target] into view below the pinned tab bar (phone layout).
Future<void> reveal(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 160, scrollable: mainScroll());
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  final tabs = find.byKey(const Key('series-tabs'));
  if (tabs.evaluate().isEmpty) return;
  final overlap =
      tester.getRect(tabs).bottom - tester.getRect(target.first).top;
  if (overlap > 0) {
    final position = tester.state<ScrollableState>(mainScroll()).position;
    position.jumpTo(position.pixels - overlap - 8);
    await tester.pumpAndSettle();
  }
}

Future<void> tapVisible(WidgetTester tester, Finder target) async {
  await reveal(tester, target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> showVolumes(WidgetTester tester) async {
  final tab = find.byKey(const Key('series-tab-volumes'));
  await tester.scrollUntilVisible(tab, 200, scrollable: mainScroll());
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

Future<void> chooseFilter(WidgetTester tester, String name) async {
  await chooseVolumeFilter(tester, name);
}

Finder row(String id) => find.byKey(ValueKey('volume-$id'));

void main() {
  testWidgets(
    'phone series header keeps its artwork band transparent while scrolling',
    (tester) async {
      final harness = await openSeries(tester);
      for (final offset in [0.0, 12.0, 100.0]) {
        tester.state<ScrollableState>(mainScroll()).position.jumpTo(offset);
        await tester.pumpAndSettle();
        final band = find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>).value.startsWith(
                'floating-header-',
              ),
        );
        expect(
          (tester.widget<DecoratedBox>(band).decoration as BoxDecoration).color,
          Colors.transparent,
        );
        expect(
          find.byKey(const Key('floating-header-back')).hitTestable(),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
      await harness.close(tester);
    },
  );

  Future<List<(String, String, String)>> intents(
    UiHarness harness,
    WidgetTester tester,
  ) async => (await tester.runAsync(
    () => ProgressStore(harness.database, savedSession.accountId).pending(),
  ))!.map((e) => (e.bookId, e.operation.name, e.revision)).toList();

  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets(
      'row mark action follows effective read/unread progress at $size',
      (tester) async {
        final harness = await openSeries(tester, size: size);
        if (size.width < 840) await showVolumes(tester);
        await showVolumeList(tester);
        final mark = find.byKey(const Key('volume-mark-read-v1'));
        await tester.ensureVisible(mark);
        await tester.pumpAndSettle();
        expect(tester.widget<IconButton>(mark).tooltip, 'Mark unread');
        expect(tester.widget<IconButton>(mark).onPressed, isNotNull);
        await tester.tap(mark);
        await settleAsync(tester, delay: const Duration(milliseconds: 30));
        expect((await intents(harness, tester)).first.$1, 'v1');
        expect((await intents(harness, tester)).first.$2, 'markUnread');
        expect(tester.widget<IconButton>(mark).tooltip, 'Mark read');
        expect(
          harness.container
              .read(seriesProgressProvider('series-a'))
              .requireValue
              .of('v1')
              .read,
          false,
        );
        await tester.tap(mark);
        await settleAsync(tester, delay: const Duration(milliseconds: 30));
        expect(tester.widget<IconButton>(mark).tooltip, 'Mark unread');
        expect(
          harness.container
              .read(seriesProgressProvider('series-a'))
              .requireValue
              .of('v1')
              .read,
          true,
        );
        final current = find.byKey(const Key('volume-mark-read-v3'));
        await tester.ensureVisible(current);
        await tester.tap(current);
        await tester.pumpAndSettle();
        expect(find.text('Mark as read?'), findsOneWidget);
        await tester.tap(find.byKey(const Key('ink-confirm-cancel')));
        await tester.pumpAndSettle();
        expect(
          harness.container
              .read(seriesProgressProvider('series-a'))
              .requireValue
              .of('v3')
              .reading,
          true,
        );
        await harness.close(tester);
      },
    );
  }

  testWidgets(
    'phone: About is the first and default tab, visible without scrolling below the header',
    (tester) async {
      final harness = await openSeries(tester);
      final tabs = find.byKey(const Key('series-tabs'));
      expect(tabs, findsOneWidget);
      final about = find.byKey(const Key('series-tab-about'));
      final volumes = find.byKey(const Key('series-tab-volumes'));
      expect(
        tester.getTopLeft(about).dx,
        lessThan(tester.getTopLeft(volumes).dx),
      );
      expect(find.text('Volumes (6)'), findsOneWidget);
      expect(tester.getBottomLeft(tabs).dy, lessThanOrEqualTo(844));
      expect(find.byKey(const Key('series-about')), findsOneWidget);
      expect(find.byType(VolumeRow), findsNothing);
      // Header content starts below the floating bubble band.
      final band = tester.getBottomLeft(
        find.byKey(const Key('floating-header-back')),
      );
      expect(
        tester.getTopLeft(find.byKey(const Key('series-title'))).dy,
        greaterThan(band.dy),
      );
      // Identity chips contain only the book count and publication status.
      expect(find.text('6 books'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('series-status')),
          matching: find.text('Ongoing'),
        ),
        findsOneWidget,
      );
      expect(find.text('Fixture Press'), findsWidgets);
      // The primary action has no series progress card above it.
      expect(
        find.text('Moonlit District 03 · Page 11/30 · 33 %'),
        findsNothing,
      );
      expect(find.byKey(const Key('series-progress')), findsNothing);
      expect(find.byKey(const Key('series-segments')), findsNothing);
      expect(find.text('2/6 read'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('detail-read')),
          matching: find.text('Resume - Moonlit District 03'),
        ),
        findsOneWidget,
      );
      // Key facts with server names; no publication details below them.
      expect(find.text('Writer Name'), findsOneWidget);
      expect(find.text('Artist Name'), findsOneWidget);
      expect(find.text('Publication details'), findsNothing);
      expect(find.text('Release date'), findsNothing);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets('compact artwork ends at the tabs above the plain content', (
    tester,
  ) async {
    final harness = await openSeries(tester, volumes: 30);
    final backdrop = find.byType(SeriesBackdrop);
    final viewport = find.byKey(const ValueKey('series-series-a'));
    expect(backdrop, findsOneWidget);
    final tabs = find.byKey(const Key('series-tabs'));
    expect(tester.getRect(backdrop).top, 0);
    final plainContent = tester.widget<DecoratedSliver>(
      find
          .descendant(of: viewport, matching: find.byType(DecoratedSliver))
          .first,
    );
    final tabBackground = find
        .ancestor(of: tabs, matching: find.byType(Material))
        .first;
    final background = Theme.of(tester.element(tabs)).scaffoldBackgroundColor;
    expect((plainContent.decoration as BoxDecoration).color, background);
    expect(tester.widget<Material>(tabBackground).color, background);
    await tester.drag(viewport, const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(tester.getRect(backdrop).top, 0);
    await showVolumes(tester);
    await tester.drag(viewport, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(tester.widget<Material>(tabBackground).color, background);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  for (final locale in languageNames.keys) {
    for (final size in [const Size(390, 844), const Size(1280, 900)]) {
      testWidgets('$locale book count and two hero pills at $size', (
        tester,
      ) async {
        final harness = await openSeries(
          tester,
          locale: locale,
          size: size,
          volumes: 1,
        );
        final hero = find.byType(SeriesHero);
        final strings = AppStrings(locale);
        for (final count in [1, 2, 5, 12, 20]) {
          if (count != 1) {
            await seedSeries(
              harness,
              tester,
              volumes: count,
              generation: 'series-page-$count',
            );
            await tester.pumpAndSettle();
          }
          expect(
            find.descendant(
              of: find.byKey(const Key('series-count')),
              matching: find.text(strings.quantity(count, 'book')),
            ),
            findsOneWidget,
          );
          final pills = tester.widget<Wrap>(
            find.descendant(of: hero, matching: find.byType(Wrap)),
          );
          expect(pills.children, hasLength(2));
          expect(find.byKey(const Key('series-status')), findsOneWidget);
          expect(
            find.descendant(
              of: hero,
              matching: find.byWidgetPredicate(
                (widget) => switch (widget.key) {
                  const Key('cover-unread') ||
                  const Key('cover-in-progress') ||
                  const Key('cover-completed') ||
                  const Key('cover-offline') => true,
                  _ => false,
                },
              ),
            ),
            findsNothing,
          );
          expect(
            find.descendant(of: hero, matching: find.text('Fixture Press')),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        }
        await harness.close(tester);
      });
    }
  }

  for (final status in ['ENDED', 'HIATUS']) {
    testWidgets('status chip is shown with its icon ($status)', (tester) async {
      final harness = await openSeries(tester, status: status);
      expect(
        find.descendant(
          of: find.byKey(const Key('series-status')),
          matching: find.text(status == 'ENDED' ? 'Ended' : 'Hiatus'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('series-status')),
          matching: find.byIcon(seriesStatusIcon(status)),
        ),
        findsOneWidget,
      );
      await harness.close(tester);
    });
  }

  testWidgets('status chip is hidden when the server has no status', (
    tester,
  ) async {
    final harness = await openSeries(tester, status: '');
    expect(find.byKey(const Key('series-status')), findsNothing);
    expect(find.byKey(const Key('series-count')), findsOneWidget);
    await harness.close(tester);
  });

  testWidgets('hero shows the overall reading progress', (tester) async {
    final harness = await openSeries(tester, volumes: 6, read: 2);
    final progress = find.byKey(const Key('series-reading-progress'));
    expect(progress, findsOneWidget);
    expect(
      find.descendant(
        of: progress,
        matching: find.textContaining('2 / 6 books read · 33 %'),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    final bar = tester.widget<LinearProgressIndicator>(
      find.descendant(
        of: progress,
        matching: find.byType(LinearProgressIndicator),
      ),
    );
    expect(bar.value, closeTo(2 / 6, 1e-9));
    await harness.close(tester);
  });

  testWidgets('server resume uses the book title without number or page', (
    tester,
  ) async {
    final harness = await openSeries(
      tester,
      resumeEntries: const [
        ResumeEntry(
          item: CatalogueItem(
            kind: CatalogueKind.book,
            id: 'v3',
            title: 'The Lantern Mystery',
            seriesId: 'series-a',
            number: 3,
            pageCount: 30,
          ),
          seriesTitle: 'Moonlit District',
          pageIndex: 10,
          pageCount: 30,
          fraction: 0,
        ),
      ],
    );
    expect(find.text('Resume - The Lantern Mystery'), findsOneWidget);
    expect(find.textContaining('Vol. 03'), findsNothing);
    await harness.close(tester);
  });

  testWidgets('scrolling keeps the tabs pinned below the band', (tester) async {
    final harness = await openSeries(tester, volumes: 30);
    await showVolumes(tester);
    final band = tester
        .getBottomLeft(find.byKey(const Key('floating-header-back')))
        .dy;
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -900),
    );
    await tester.pumpAndSettle();
    final tabs = tester.getRect(find.byKey(const Key('series-tabs')));
    expect(tabs.top, greaterThanOrEqualTo(band));
    expect(tabs.top, lessThan(band + InkFloatingHeader.barExtent));
    expect(find.byKey(const Key('floating-header-title')), findsOneWidget);
    await harness.close(tester);
  });

  testWidgets(
    'compact volumes default to a list with status rows; the grid is optional',
    (tester) async {
      final harness = await openSeries(tester);
      await showVolumes(tester);
      expect(find.byType(VolumeRow), findsWidgets);
      expect(find.byType(VolumeTile), findsNothing);
      expect(
        find.descendant(of: row('v1'), matching: find.text('30 pages · Read')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: row('v3'),
          matching: find.text('30 pages · In progress · 33 %'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('volume-progress-v3')), findsOneWidget);
      expect(
        find.descendant(
          of: row('v4'),
          matching: find.text('30 pages · Unread'),
        ),
        findsOneWidget,
      );
      await tapVolumeOption(tester, 'volume-view');
      await tester.pumpAndSettle();
      expect(find.byType(VolumeTile), findsWidgets);
      expect(find.byType(VolumeRow), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('volume-tile-v1')),
          matching: find.byKey(const Key('cover-completed')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('volume-tile-v3')),
          matching: find.byKey(const Key('cover-in-progress')),
        ),
        findsOneWidget,
      );
      await tapVolumeOption(tester, 'volume-view');
      await tester.pumpAndSettle();
      expect(find.byType(VolumeRow), findsWidgets);
      // Tapping a row opens the reader.
      await tapVisible(tester, row('v4'));
      expect(
        tester.widget<ReaderScreen>(find.byType(ReaderScreen)).bookId,
        'v4',
      );
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets('filters and reverse order', (tester) async {
    final harness = await openSeries(tester);
    await showVolumes(tester);
    await chooseFilter(tester, 'unread');
    expect(row('v1'), findsNothing);
    expect(row('v3'), findsNothing);
    expect(row('v4'), findsOneWidget);
    await chooseFilter(tester, 'inProgress');
    expect(find.byType(VolumeRow), findsOneWidget);
    expect(row('v3'), findsOneWidget);
    await chooseFilter(tester, 'downloaded');
    expect(find.text('No volumes match this filter.'), findsOneWidget);
    await chooseFilter(tester, 'all');
    final first = tester.getTopLeft(row('v1')).dy;
    expect(first, lessThan(tester.getTopLeft(row('v2')).dy));
    await tapVolumeOption(tester, 'volume-order');
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(row('v6')).dy,
      lessThan(tester.getTopLeft(row('v5')).dy),
    );
    await harness.close(tester);
  });

  testWidgets('jump to current volume in a long series', (tester) async {
    final harness = await openSeries(
      tester,
      volumes: 74,
      read: 40,
      current: 41,
    );
    await showVolumes(tester);
    expect(row('v41'), findsNothing);
    expect(find.byKey(const Key('series-segments')), findsNothing);
    final jump = find.byKey(const Key('volume-jump'));
    expect(
      find.descendant(
        of: jump,
        matching: find.text('Jump to current volume · Moonlit District 41'),
      ),
      findsOneWidget,
    );
    await tester.tap(jump);
    await tester.pumpAndSettle();
    final target = tester.getRect(row('v41'));
    final tabs = tester.getRect(find.byKey(const Key('series-tabs')));
    expect(target.top, greaterThanOrEqualTo(tabs.bottom - 1));
    expect(target.bottom, lessThanOrEqualTo(844));
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  for (final size in [
    const Size(320, 640),
    const Size(844, 390),
    const Size(1280, 800),
    const Size(800, 1280),
  ]) {
    testWidgets(
      'selection stays compact with 48dp actions at $size and 200% text',
      (tester) async {
        final harness = await openSeries(
          tester,
          size: size,
          textScale: 2,
          ebooks: true,
        );
        if (find
            .byKey(const Key('volume-options'))
            .hitTestable()
            .evaluate()
            .isEmpty) {
          await showVolumes(tester);
        }
        final about = find.byKey(const Key('series-about-pane'));
        final before = about.evaluate().isEmpty ? null : tester.getRect(about);
        await tapVolumeOption(tester, 'volume-select');
        await tester.pumpAndSettle();
        if (before != null) {
          expect(tester.getRect(about), before);
          expect(
            before.bottom,
            greaterThan(
              tester.getTopLeft(find.byKey(const Key('selection-bar'))).dy,
            ),
          );
        }
        final actions = [
          'selection-close',
          'selection-all',
          'selection-read',
          'selection-unread',
          'selection-download',
        ].map((key) => find.byKey(Key(key))).toList();
        final tops = <double>{};
        for (final action in actions) {
          expect(action.hitTestable(), findsOneWidget);
          final rect = tester.getRect(action);
          expect(rect.width, greaterThanOrEqualTo(48));
          expect(rect.height, greaterThanOrEqualTo(48));
          tops.add(rect.top);
        }
        expect(tops, hasLength(1));
        expect(
          tester.getSize(find.byKey(const Key('selection-bar'))).height,
          lessThanOrEqualTo(80),
        );
        await tester.tap(find.byKey(const Key('selection-all')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key('selection-download')))
              .onPressed,
          isNotNull,
        );
        await tester.tap(find.byKey(const Key('selection-close')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('selection-bar')), findsNothing);
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }

  testWidgets(
    'multi-select marks read and unread through the outbox with batch confirmation',
    (tester) async {
      final harness = await openSeries(tester);
      await showVolumes(tester);
      await tapVolumeOption(tester, 'volume-select');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('selection-bar')), findsOneWidget);
      await tapVisible(tester, row('v4'));
      await tapVisible(tester, row('v5'));
      expect(find.byTooltip('Selected: 2 volumes'), findsOneWidget);
      await tester.tap(find.byKey(const Key('selection-read')));
      await tester.pumpAndSettle();
      expect(find.text('Mark as read?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ink-confirm-cancel')));
      await tester.pumpAndSettle();
      expect(await intents(harness, tester), isEmpty);
      await tester.tap(find.byKey(const Key('selection-read')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ink-confirm-accept')));
      await tester.pumpAndSettle();
      expect(await intents(harness, tester), [
        ('v4', 'complete', ProgressIntent.anyRevision),
        ('v5', 'complete', ProgressIntent.anyRevision),
      ]);
      // Optimistic: the rows show the local state before any upload.
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: row('v4'), matching: find.text('30 pages · Read')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('selection-bar')), findsNothing);
      expect(
        harness.container
            .read(seriesProgressProvider('series-a'))
            .requireValue
            .readCount,
        4,
      );
      expect(
        tester
            .widget<BookCover>(
              find.descendant(of: row('v4'), matching: find.byType(BookCover)),
            )
            .muted,
        isTrue,
      );
      // Let the floating confirmation clear the bottom-right tools.
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      // A single selected volume needs no confirmation.
      await tapVolumeOption(tester, 'volume-select');
      await tester.pumpAndSettle();
      await tapVisible(tester, row('v1'));
      expect(
        tester
            .widget<BookCover>(
              find.descendant(of: row('v1'), matching: find.byType(BookCover)),
            )
            .muted,
        isTrue,
      );
      await tester.tap(find.byKey(const Key('selection-unread')));
      await tester.pumpAndSettle();
      expect(find.text('Mark as unread?'), findsNothing);
      expect((await intents(harness, tester)).first, (
        'v1',
        'markUnread',
        ProgressIntent.anyRevision,
      ));
      expect(
        tester
            .widget<BookCover>(
              find.descendant(of: row('v1'), matching: find.byType(BookCover)),
            )
            .muted,
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('volume context menu offers download at $size', (tester) async {
      final harness = await openSeries(tester, size: size, current: 1, read: 0);
      if (size.width < 600) {
        await showVolumes(tester);
      }
      final tile = find.byKey(const ValueKey('volume-v1'));
      await reveal(tester, tile);
      await tester.longPress(tile);
      await tester.pumpAndSettle();
      expect(find.text('Download volume'), findsOneWidget);
      await tester.tap(find.text('Download volume'));
      await tester.pumpAndSettle();
      // This fixture has no download coordinator; failure must be reported.
      expect(
        find.text(
          'Unable to queue this download. Check connection and storage quota.',
        ),
        findsOneWidget,
      );
      await harness.close(tester);
    });
  }

  testWidgets('mark previous volumes as read from the row menu', (
    tester,
  ) async {
    final harness = await openSeries(tester, read: 1, current: null);
    await showVolumes(tester);
    await reveal(tester, row('v4'));
    await tester.longPress(row('v4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark previous volumes as read'));
    await tester.pumpAndSettle();
    expect(find.text('Mark previous volumes as read?'), findsOneWidget);
    expect(
      find.textContaining('Unread volumes before this one: 2 volumes.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('ink-confirm-accept')));
    await tester.pumpAndSettle();
    expect((await intents(harness, tester)).map((e) => e.$1), ['v2', 'v3']);
    expect(
      harness.container
          .read(seriesProgressProvider('series-a'))
          .requireValue
          .readCount,
      3,
    );
    await harness.close(tester);
  });

  testWidgets(
    'series download confirms every book without entering selection',
    (tester) async {
      final harness = await openSeries(tester);
      await tester.tap(find.byKey(const Key('detail-download')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('selection-bar')), findsNothing);
      expect(find.text('Download volumes?'), findsOneWidget);
      expect(
        find.text(
          'Selection: 6 books. The volumes are added to the download queue.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('ink-confirm-cancel')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('selection-bar')), findsNothing);
      await harness.close(tester);
    },
  );

  testWidgets('ebook author pages omit the current-volume jump in long lists', (
    tester,
  ) async {
    final harness = await openSeries(
      tester,
      size: const Size(1280, 800),
      ebooks: true,
      volumes: 30,
      current: 21,
    );
    expect(find.byKey(const Key('volume-jump')), findsNothing);
    expect(find.byKey(const Key('detail-read')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  for (final readWithButton in [false, true]) {
    for (final size in [const Size(1280, 800), const Size(1000, 1400)]) {
      testWidgets(
        'ebook list first tap focuses metadata, next action reads at $size (button $readWithButton)',
        (tester) async {
          final harness = await openSeries(
            tester,
            size: size,
            ebooks: true,
            read: 0,
            current: null,
          );
          await showVolumeList(tester);
          final router = harness.container.read(routerProvider);
          final pane = find.byKey(const Key('series-volumes-pane'));
          final scroll = tester
              .state<ScrollableState>(
                find
                    .descendant(of: pane, matching: find.byType(Scrollable))
                    .first,
              )
              .position;
          final before = scroll.pixels;
          final remote = harness.repository.remote as FakeCatalogueRemote;
          final calls = remote.calls;
          final row = find.byKey(const ValueKey('volume-v4'));
          await tester.tap(
            find.descendant(
              of: row,
              matching: find.text('Moonlit District 04'),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(ReaderScreen), findsNothing);
          expect(
            tester.widget<BookDetailHero>(find.byType(BookDetailHero)).item.id,
            'v4',
          );
          expect(
            tester.widget<SeriesAbout>(find.byType(SeriesAbout)).item.summary,
            'Synopsis for ebook 4.',
          );
          expect(tester.widget<VolumeRow>(row).focused, isTrue);
          expect(scroll.pixels, before);
          expect(remote.calls, calls);
          expect(
            await tester.runAsync(
              () => ProgressStore(
                harness.database,
                harness.repository.store.accountId,
              ).pending(),
            ),
            isEmpty,
          );
          if (readWithButton) {
            final action = find.byKey(const Key('book-detail-read'));
            await tester.ensureVisible(action);
            await tester.pumpAndSettle();
            await tester.tap(action);
          } else {
            await tester.tap(
              find.descendant(
                of: row,
                matching: find.text('Moonlit District 04'),
              ),
            );
          }
          await tester.pumpAndSettle();
          expect(
            tester.widget<ReaderScreen>(find.byType(ReaderScreen)).bookId,
            'v4',
          );
          router.pop();
          await tester.pumpAndSettle();
          expect(
            tester.widget<BookDetailHero>(find.byType(BookDetailHero)).item.id,
            'v4',
          );
          expect(scroll.pixels, before);
          expect(tester.takeException(), isNull);
          await harness.close(tester);
        },
      );
    }
  }

  testWidgets(
    'ebook grid focus replaces selection and survives portrait resize at 200% text',
    (tester) async {
      final harness = await openSeries(
        tester,
        size: const Size(1280, 800),
        textScale: 2,
        ebooks: true,
        read: 0,
        current: null,
      );
      await tapVolumeOption(tester, 'volume-view');
      await tester.pumpAndSettle();
      expect(find.byType(VolumeTile), findsWidgets);
      for (final id in ['v2', 'v4']) {
        final tile = find.byKey(ValueKey('volume-tile-$id'));
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(find.byType(ReaderScreen), findsNothing);
        expect(
          tester.widget<BookDetailHero>(find.byType(BookDetailHero)).item.id,
          id,
        );
        expect(tester.widget<VolumeTile>(tile).focused, isTrue);
      }
      tester.view.physicalSize = const Size(800, 1280);
      await tester.pumpAndSettle();
      expect(
        tester.widget<BookDetailHero>(find.byType(BookDetailHero)).item.id,
        'v4',
      );
      expect(find.byType(ReaderScreen), findsNothing);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets('ebook series counts books and downloads zero-page originals', (
    tester,
  ) async {
    final harness = await openSeries(
      tester,
      ebooks: true,
      read: 0,
      current: null,
    );
    expect(find.text('6 books'), findsOneWidget);
    expect(find.text('6 volumes'), findsNothing);
    await tester.tap(find.byKey(const Key('detail-download')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Selection: 6 books. The volumes are added to the download queue.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('ink-confirm-accept')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ink-confirm-cancel')));
    await tester.pumpAndSettle();
    await harness.close(tester);
  });

  testWidgets(
    'series status action confirms all read and cancellation preserves progress',
    (tester) async {
      final harness = await openSeries(tester);
      await tester.tap(find.byKey(const Key('detail-mark')));
      await tester.pumpAndSettle();
      expect(find.text('Mark read'), findsOneWidget);
      expect(find.text('Mark unread'), findsOneWidget);
      await tester.tap(find.text('Mark read'));
      await tester.pumpAndSettle();
      expect(find.text('Mark as read?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ink-confirm-accept')));
      await tester.pumpAndSettle();
      expect((await intents(harness, tester)).length, 4);
      expect(
        harness.container
            .read(seriesProgressProvider('series-a'))
            .requireValue
            .readCount,
        6,
      );
      await tester.tap(find.byKey(const Key('detail-mark')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark unread'));
      await tester.pumpAndSettle();
      expect(find.text('Mark as unread?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ink-confirm-cancel')));
      await tester.pumpAndSettle();
      expect(
        harness.container
            .read(seriesProgressProvider('series-a'))
            .requireValue
            .readCount,
        6,
      );
      expect((await intents(harness, tester)).length, 4);
      await harness.close(tester);
    },
  );

  testWidgets(
    'scroll frames rebuild no rows; a progress change rebuilds only its row',
    (tester) async {
      final harness = await openSeries(tester, volumes: 30);
      await showVolumes(tester);
      final rebuilt = <Key?>[];
      final previous = debugOnRebuildDirtyWidget;
      // Elements that exist now; later first builds of rows entering the
      // cache extent are not rebuilds.
      final existing = find.byType(VolumeRow).evaluate().toSet();
      debugOnRebuildDirtyWidget = (element, _) {
        if (existing.contains(element)) rebuilt.add(element.widget.key);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      final position = tester.state<ScrollableState>(mainScroll()).position;
      for (var i = 0; i < 5; i++) {
        position.jumpTo(position.pixels + 3);
        await tester.pump();
      }
      expect(rebuilt, isEmpty);
      final before = tester.widget(row('v5'));
      await tester.runAsync(
        () => ProgressStore(
          harness.database,
          savedSession.accountId,
        ).mark([const ProgressMark(bookId: 'v4', pageCount: 30)], read: true),
      );
      await settleAsync(tester, delay: const Duration(milliseconds: 50));
      expect(rebuilt.toSet(), {const ValueKey('volume-v4')});
      // The cached sliver was reused: other rows keep their widget.
      expect(tester.widget(row('v5')), same(before));
      expect(
        find.descendant(of: row('v4'), matching: find.text('30 pages · Read')),
        findsOneWidget,
      );
      debugOnRebuildDirtyWidget = previous;
      await harness.close(tester);
    },
  );

  for (final size in [
    const Size(390, 844),
    const Size(844, 390),
    const Size(1280, 800),
  ]) {
    for (final fromReader in [false, true]) {
      testWidgets(
        'genre opens a visible filtered catalogue at $size (reader parent $fromReader)',
        (tester) async {
          final harness = await openSeries(tester, size: size);
          final router = harness.container.read(routerProvider);
          if (fromReader) {
            unawaited(
              router.pushNamed<void>(
                'reader-parent',
                pathParameters: {'id': 'series-a'},
                queryParameters: {'book': 'v3'},
              ),
            );
            await tester.pumpAndSettle();
          }
          final parent = tester.state(find.byType(SeriesDetailScreen));
          final remote = harness.repository.remote as FakeCatalogueRemote;
          final requests = remote.calls;
          await tapVisible(tester, find.byKey(const ValueKey('genre-Mystery')));
          final screen = tester.widget<CatalogueScreen>(
            find.byType(CatalogueScreen),
          );
          expect(screen.kind, CatalogueKind.series);
          expect(
            screen.initialFilters.values[CatalogueFacet.genres],
            'Mystery',
          );
          expect(find.byType(CatalogueScreen).hitTestable(), findsOneWidget);
          await tester.ensureVisible(find.text('Moonlit District'));
          await tester.pumpAndSettle();
          expect(find.text('Moonlit District').hitTestable(), findsOneWidget);
          final browse = tester.state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(CatalogueScreen),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -100),
          );
          await tester.pumpAndSettle();
          expect(browse.position.hasPixels, isTrue);
          expect(remote.calls, requests);
          await tester.ensureVisible(find.text('Moonlit District'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Moonlit District'));
          await tester.pumpAndSettle();
          expect(find.byType(SeriesDetailScreen).hitTestable(), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.byType(CatalogueScreen).hitTestable(), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(tester.state(find.byType(SeriesDetailScreen)), same(parent));
          expect(find.byType(CatalogueScreen), findsNothing);
          expect(tester.takeException(), isNull);
          await harness.close(tester);
        },
      );
    }
  }

  testWidgets('About shows genre chips and key facts above the synopsis', (
    tester,
  ) async {
    final harness = await openSeries(tester, readingDirection: 'RIGHT_TO_LEFT');
    final genres = find.byKey(const Key('series-genres'));
    final facts = find.byKey(const Key('series-key-facts'));
    final synopsis = find.byKey(const Key('series-synopsis'));
    expect(genres, findsOneWidget);
    expect(facts, findsOneWidget);
    // Each genre chip carries an icon.
    expect(
      find.descendant(of: genres, matching: find.byType(Icon)),
      findsWidgets,
    );
    expect(tester.getTopLeft(genres).dy, lessThan(tester.getTopLeft(facts).dy));
    expect(
      tester.getTopLeft(facts).dy,
      lessThan(tester.getTopLeft(synopsis).dy),
    );
    for (final text in [
      'Penciller',
      'Artist Name',
      'Publisher',
      'Year',
      '2019',
      'Type',
      'Manga',
    ]) {
      expect(
        find.descendant(of: facts, matching: find.text(text)),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets('a series without a reading direction has no Type fact', (
    tester,
  ) async {
    final harness = await openSeries(tester);
    final facts = find.byKey(const Key('series-key-facts'));
    expect(
      find.descendant(of: facts, matching: find.text('Year')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: facts, matching: find.text('Type')),
      findsNothing,
    );
    await harness.close(tester);
  });

  testWidgets('the synopsis is shown in full without a disclosure', (
    tester,
  ) async {
    final harness = await openSeries(tester);
    expect(find.byKey(const Key('detail-summary-toggle')), findsNothing);
    expect(find.text('Read more'), findsNothing);
    final synopsis = tester.widget<Text>(
      find.byKey(const Key('series-synopsis')),
    );
    expect(synopsis.maxLines, isNull);
    await harness.close(tester);
  });

  for (final size in [const Size(1280, 800), const Size(1366, 1024)]) {
    testWidgets('wide window: two panes without tabs at $size', (tester) async {
      final harness = await openSeries(
        tester,
        size: size,
        volumes: 30,
        current: 1,
        read: 0,
      );
      expect(find.byKey(const Key('series-tabs')), findsNothing);
      expect(find.byKey(const Key('series-about-pane')), findsOneWidget);
      expect(find.byKey(const Key('series-progress')), findsNothing);
      expect(find.byKey(const Key('series-segments')), findsNothing);
      expect(find.byKey(const Key('series-volumes-pane')), findsOneWidget);
      expect(find.byKey(const Key('series-volumes-heading')), findsNothing);
      expect(find.text('Volumes (30)'), findsNothing);
      // About content and volumes are visible together.
      expect(find.byType(SeriesAbout), findsOneWidget);
      final first = find.byKey(const ValueKey('volume-v1'));
      final second = find.byKey(const ValueKey('volume-v2'));
      expect(find.byType(VolumeTile), findsNothing);
      // The wide pane starts with vertically stacked volume rows.
      expect(
        tester.getTopLeft(first).dy,
        lessThan(tester.getTopLeft(second).dy),
      );
      expect(tester.getTopLeft(first).dx, tester.getTopLeft(second).dx);
      await tester.tap(find.byKey(const Key('volume-options')));
      await tester.pumpAndSettle();
      expect(find.text('Show grid'), findsOneWidget);
      await tester.tap(find.byKey(const Key('volume-options')));
      await tester.pumpAndSettle();
      // Hero content clears Back; the volume toolbar starts at the pane top.
      final band = tester
          .getBottomLeft(find.byKey(const Key('floating-header-back')))
          .dy;
      expect(
        tester.getTopLeft(find.byKey(const Key('series-title'))).dy,
        greaterThan(band),
      );
      // The filters and options float over the pane's bottom right corner.
      final tools = tester.getRect(find.byType(VolumeFloatingTools));
      expect(tools.right, greaterThan(size.width - 80));
      expect(tools.bottom, lessThanOrEqualTo(size.height - 16));
      // Scrolling the volume pane does not move the About pane.
      final title = tester.getTopLeft(find.byKey(const Key('series-title')));
      final toolbar = tester.getRect(find.byType(VolumeFloatingTools));
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byKey(const Key('series-volumes-pane')),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      await tester.drag(
        find.byKey(const Key('series-volumes-pane')),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(const Key('series-title'))), title);
      expect(tester.getRect(find.byType(VolumeFloatingTools)), toolbar);
      expect(position.pixels, greaterThan(0));
      await chooseFilter(tester, 'unread');
      expect(
        tester
            .widget<VolumeFloatingTools>(find.byType(VolumeFloatingTools))
            .controller
            .filter,
        VolumeFilter.unread,
      );
      // View controls remain accessible after both list and grid scrolling.
      await tapVolumeOption(tester, 'volume-view');
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('series-volumes-pane')),
        const Offset(0, -250),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(VolumeFloatingTools)), toolbar);
      expect(
        find.byKey(const Key('volume-options')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    });
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'tablet opens at the current row and can jump back after scrolling at $scale',
      (tester) async {
        final harness = await openSeries(
          tester,
          size: const Size(1280, 800),
          textScale: scale,
          volumes: 74,
          read: 40,
          current: 42,
        );
        final pane = find.byKey(const Key('series-volumes-pane'));
        // Nothing is pinned above the volumes: tools float instead.
        expect(
          find.descendant(of: pane, matching: find.byType(PinnedHeaderSliver)),
          findsNothing,
        );
        final previous = find.byKey(const ValueKey('volume-v41'));
        final current = find.byKey(const ValueKey('volume-v42'));
        expect(
          find.descendant(
            of: current,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is DecoratedBox &&
                  widget.position == DecorationPosition.foreground &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration as BoxDecoration).border != null,
            ),
          ),
          findsNothing,
        );
        final target = tester.getRect(current);
        final toolbarBottom = tester.getTopLeft(pane).dy;
        expect(target.top, closeTo(toolbarBottom + InkSpace.md, 1));
        expect(tester.getTopLeft(previous).dy, lessThan(target.top));
        expect(tester.getTopLeft(previous).dx, target.left);
        final scroll = tester.widget<CustomScrollView>(pane).controller!;
        scroll.jumpTo(0);
        await tester.pumpAndSettle();
        expect(scroll.offset, 0);
        await tester.tap(find.byKey(const Key('volume-jump')));
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(current).dy,
          closeTo(toolbarBottom + InkSpace.md, 1),
        );
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }

  testWidgets(
    'wide pane leaves a visible current volume in place at 200% text',
    (tester) async {
      final harness = await openSeries(
        tester,
        size: const Size(1280, 800),
        textScale: 2,
      );
      final pane = find.byKey(const Key('series-volumes-pane'));
      final scroll = tester.widget<CustomScrollView>(pane).controller!;
      // v3 is visible without scrolling: earlier rows stay fully below the
      // pinned toolbar instead of being pushed under it.
      expect(scroll.offset, 0);
      expect(
        tester.getTopLeft(row('v1')).dy,
        greaterThanOrEqualTo(tester.getTopLeft(pane).dy),
      );
      expect(row('v3').hitTestable(), findsOneWidget);
      await harness.close(tester);
    },
  );

  testWidgets('tablet can align the last row and select volumes on the right', (
    tester,
  ) async {
    final harness = await openSeries(
      tester,
      size: const Size(1280, 800),
      volumes: 22,
      read: 21,
      current: 22,
    );
    final tile = find.byKey(const ValueKey('volume-v22'));
    expect(
      tester.getTopLeft(tile).dy,
      closeTo(
        tester.getTopLeft(find.byKey(const Key('series-volumes-pane'))).dy +
            InkSpace.md,
        1,
      ),
    );
    final mark = tester.widget<IconButton>(
      find.byKey(const Key('detail-mark')),
    );
    expect((mark.icon as Icon).icon, InkIcons.check);

    await tapVolumeOption(tester, 'volume-select');
    await tester.pumpAndSettle();
    final gridCheck = find.byKey(const ValueKey('volume-check-v22'));
    expect(
      tester.getCenter(gridCheck).dx,
      greaterThan(tester.getCenter(tile).dx),
    );
    await tester.tap(gridCheck);
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(gridCheck).value, isTrue);

    final pane = find.byKey(const Key('series-volumes-pane'));
    tester.widget<CustomScrollView>(pane).controller!.jumpTo(0);
    await tester.pumpAndSettle();
    await showVolumeList(tester);
    final listCheck = find.byKey(const ValueKey('volume-check-v1'));
    expect(
      tester.getCenter(listCheck).dx,
      greaterThan(tester.getCenter(row('v1')).dx),
    );
    await tester.tap(listCheck);
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(listCheck).value, isTrue);
    await harness.close(tester);
  });

  testWidgets('wide series keeps the chosen view across resize', (
    tester,
  ) async {
    final harness = await openSeries(tester, size: const Size(1280, 800));
    expect(find.byType(VolumeTile), findsNothing);
    expect(find.byType(VolumeRow), findsWidgets);
    for (final size in [const Size(800, 1280), const Size(1280, 800)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      if (size.width < 840) await showVolumes(tester);
      expect(find.byType(VolumeRow), findsWidgets);
      expect(find.byType(VolumeTile), findsNothing);
    }
    await tapVolumeOption(tester, 'volume-view');
    await tester.pumpAndSettle();
    expect(find.byType(VolumeTile), findsWidgets);
    tester.view.physicalSize = const Size(800, 1280);
    await tester.pumpAndSettle();
    expect(find.byType(VolumeTile), findsWidgets);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets(
    'portrait tablet keeps tabs and shows a single-column volume list',
    (tester) async {
      final harness = await openSeries(
        tester,
        size: const Size(800, 1280),
        volumes: 8,
      );
      expect(find.byKey(const Key('series-tabs')), findsOneWidget);
      await showVolumes(tester);
      expect(
        tester.getTopLeft(row('v1')).dy,
        lessThan(tester.getTopLeft(row('v2')).dy),
      );
      final firstCover = find.descendant(
        of: row('v1'),
        matching: find.byType(BookCover),
      );
      expect(tester.getSize(firstCover).width, 48);
      expect(
        tester
            .getRect(row('v1'))
            .contains(tester.getRect(firstCover).bottomRight),
        isTrue,
      );
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  for (final size in [const Size(320, 640), const Size(390, 844)]) {
    testWidgets('200% text keeps the page usable at $size', (tester) async {
      final harness = await openSeries(tester, size: size, textScale: 2);
      expect(find.byKey(const Key('detail-read')), findsOneWidget);
      await showVolumes(tester);
      expect(find.byType(VolumeRow), findsWidgets);
      await tapVolumeOption(tester, 'volume-view');
      await tester.pumpAndSettle();
      expect(find.byType(VolumeTile), findsWidgets);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    });
  }

  testWidgets('French labels', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await UiHarness.create(
      tester,
      preferences: const UiPreferences(locale: 'fr'),
      resumeEntries: const [],
      refreshCatalogue: false,
    );
    addTearDown(() => harness.close(tester));
    await seedSeries(harness, tester);
    await harness.mount(tester);
    unawaited(
      harness.container.read(routerProvider).push('/catalogue/series/series-a'),
    );
    await tester.pumpAndSettle();
    expect(find.text('6 livres'), findsOneWidget);
    expect(find.text('À propos'), findsOneWidget);
    expect(find.text('Tomes (6)'), findsOneWidget);
    expect(find.text('Reprendre - Moonlit District 03'), findsOneWidget);
    expect(find.text('2/6 lus'), findsNothing);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });
}
