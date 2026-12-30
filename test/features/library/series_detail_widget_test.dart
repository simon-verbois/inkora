import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/icons/inkora_icons.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/app/widgets/ink_surface.dart';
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
  List<String> genres = const ['Mystery', 'Drama'],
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
        genres: genres,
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
  List<String> genres = const ['Mystery', 'Drama'],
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
    genres: genres,
  );
  await harness.mount(tester, textScale: textScale, captureKey: captureKey);
  unawaited(
    harness.container.read(routerProvider).push('/catalogue/series/series-a'),
  );
  await tester.pumpAndSettle();
  return harness;
}

Future<void> showVolumeList(WidgetTester tester) async {
  final options = tester.widget<VolumeOptionsButton>(
    find.byType(VolumeOptionsButton),
  );
  if (options.controller.grid) {
    await tapVolumeOption(tester, 'volume-view');
    await tester.pumpAndSettle();
  }
}

Finder mainScroll() {
  final wide = find.byKey(const Key('series-about-pane'));
  return find
      .descendant(
        of: wide.evaluate().isNotEmpty
            ? wide
            : find.byKey(const ValueKey('series-series-a')),
        matching: find.byType(Scrollable),
      )
      .first;
}

Future<void> showAbout(WidgetTester tester) async {
  if (find.byKey(const Key('series-about-pane')).evaluate().isNotEmpty) return;
  final about = find.byKey(const Key('series-tab-about'));
  if (about.evaluate().isEmpty) {
    await tester.scrollUntilVisible(about, 150, scrollable: mainScroll());
  }
  final header = tester.renderObject<RenderSliver>(
    find
        .ancestor(of: about, matching: find.byType(SliverPersistentHeader))
        .first,
  );
  final position = tester.state<ScrollableState>(mainScroll()).position;
  position.jumpTo(
    header.constraints.precedingScrollExtent.clamp(0, position.maxScrollExtent),
  );
  await tester.pumpAndSettle();
  await tester.tap(about);
  await tester.pumpAndSettle();
}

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

Finder row(String id) => find.byKey(ValueKey('volume-$id'));

void main() {
  testWidgets(
    'phone detail toolbar and dock stay fixed while the hero scrolls',
    (tester) async {
      final harness = await openSeries(tester);
      final toolbar = find.byKey(const Key('catalogue-detail-toolbar'));
      final navigation = find.byKey(const Key('open-libraries'));
      final topBounds = tester.getRect(toolbar);
      final bottomBounds = tester.getRect(navigation);
      for (final offset in [0.0, 12.0, 100.0]) {
        tester.state<ScrollableState>(mainScroll()).position.jumpTo(offset);
        await tester.pumpAndSettle();
        expect(tester.getRect(toolbar), topBounds);
        expect(tester.getRect(navigation), bottomBounds);
        expect(
          find.byKey(const Key('detail-back')).hitTestable(),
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

  testWidgets('phone opens on the Volumes tab and keeps About available', (
    tester,
  ) async {
    final harness = await openSeries(tester);
    final tabs = find.byKey(const Key('series-tabs'));
    expect(tabs, findsOneWidget);
    final about = find.byKey(const Key('series-tab-about'));
    final volumes = find.byKey(const Key('series-tab-volumes'));
    expect(
      tester.getTopLeft(volumes).dx,
      lessThan(tester.getTopLeft(about).dx),
    );
    expect(find.text('Volumes (6)'), findsOneWidget);
    expect(tester.getBottomLeft(tabs).dy, lessThanOrEqualTo(844));
    expect(find.byKey(const Key('series-about')), findsNothing);
    expect(find.byType(VolumeRow), findsWidgets);
    await tester.tap(about);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('series-about')), findsOneWidget);
    // The hero starts below the fixed toolbar.
    final band = tester.getBottomLeft(find.byKey(const Key('detail-back')));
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
    expect(find.text('Moonlit District 03 · Page 11/30 · 33 %'), findsNothing);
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
  });

  testWidgets('compact tabs and content share the catalogue background', (
    tester,
  ) async {
    final harness = await openSeries(tester, volumes: 30);
    final viewport = find.byKey(const ValueKey('series-series-a'));
    final tabs = find.byKey(const Key('series-tabs'));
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
            find.byKey(const Key('series-hero-facts')),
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

  testWidgets('the toolbar takes the series title over once the hero scrolls '
      'away', (tester) async {
    final harness = await openSeries(tester, volumes: 40, read: 0);
    double opacity() => tester
        .widget<AnimatedOpacity>(find.byKey(const Key('detail-toolbar-title')))
        .opacity;
    expect(opacity(), 0);
    await tester.drag(mainScroll(), const Offset(0, -40));
    await tester.pumpAndSettle();
    // The hero title is still partly below the toolbar.
    expect(opacity(), 0);
    await tester.drag(mainScroll(), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(opacity(), 1);
    expect(
      find.descendant(
        of: find.byKey(const Key('catalogue-detail-toolbar')),
        matching: find.text('Moonlit District'),
      ),
      findsOneWidget,
    );
    await tester.drag(mainScroll(), const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(opacity(), 0);
    await harness.close(tester);
  });

  testWidgets('hero has no overall reading progress bar', (tester) async {
    final harness = await openSeries(tester, volumes: 6, read: 2);
    expect(find.byKey(const Key('series-reading-progress')), findsNothing);
    expect(find.textContaining('books read'), findsNothing);
    await harness.close(tester);
  });

  testWidgets(
    'the scroll thumb can be dragged to cross a long series quickly',
    (tester) async {
      final harness = await openSeries(
        tester,
        volumes: 300,
        read: 0,
        current: null,
      );
      final position = tester.state<ScrollableState>(mainScroll()).position;
      await tester.drag(mainScroll(), const Offset(0, -400));
      final scrollbar = tester.state(
        find.byWidgetPredicate((w) => w is RawScrollbar).first,
      ) as RawScrollbarState;
      // Wait for the thumb to fade in and the fling to end.
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        // ignore: invalid_use_of_protected_member
        final opacity = scrollbar.scrollbarPainter.fadeoutOpacityAnimation;
        if (opacity.value == 1) {
          break;
        }
      }
      final before = position.pixels;
      final track = tester.getRect(find.byType(Scrollbar).first);
      final viewport = position.viewportDimension;
      // The thumb's track stops short of the toolbar and the floating bars.
      final padding = MediaQuery.paddingOf(
        tester.element(find.byType(Scrollbar).first),
      );
      final thumbTop =
          padding.top +
          before /
              (position.maxScrollExtent + viewport) *
              (viewport - padding.vertical);
      final gesture = await tester.startGesture(
        Offset(track.right - 4, track.top + thumbTop + 8),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(0, 200));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(position.pixels - before, greaterThan(200 * 10));
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets('a long series has no jump-to-current-volume button', (
    tester,
  ) async {
    final harness = await openSeries(
      tester,
      volumes: 74,
      read: 40,
      current: 41,
    );
    await showVolumes(tester);
    expect(find.byKey(const Key('volume-jump')), findsNothing);
    expect(find.textContaining('Jump to current volume'), findsNothing);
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
          // The pane itself: the bar also clears the floating navigation.
          tester
              .getSize(
                find.descendant(
                  of: find.byKey(const Key('selection-bar')),
                  matching: find.byType(InkOverlaySurface),
                ),
              )
              .height,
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
    expect(find.byKey(const Key('detail-read')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  for (final (size, ebooks) in [
    (const Size(390, 844), false),
    (const Size(1280, 800), true),
  ]) {
    testWidgets('volume details retain the series and reader at $size', (
      tester,
    ) async {
      final harness = await openSeries(tester, size: size, ebooks: ebooks);
      final scroll = size.width < 840
          ? mainScroll()
          : find
                .descendant(
                  of: find.byKey(const Key('series-volumes-pane')),
                  matching: find.byType(Scrollable),
                )
                .first;
      final position = tester.state<ScrollableState>(scroll).position;
      final item = find.byKey(const ValueKey('volume-v3'));
      if (size.width < 840) {
        await reveal(tester, item);
      } else {
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
      }
      final before = position.pixels;
      await tester.tap(
        find.descendant(of: item, matching: find.text('Moonlit District 03')),
      );
      await tester.pumpAndSettle();
      if (!ebooks) {
        expect(find.byType(BookDetailScreen), findsNothing);
        expect(
          tester.widget<ReaderScreen>(find.byType(ReaderScreen)).bookId,
          'v3',
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(SeriesDetailScreen), findsOneWidget);
        expect(position.pixels, closeTo(before, 1));
        await harness.close(tester);
        return;
      }
      expect(find.byType(BookDetailScreen), findsOneWidget);
      expect(find.byType(ReaderScreen), findsNothing);
      expect(find.byKey(const Key('open-libraries')), findsOneWidget);
      expect(find.byKey(const Key('detail-series-link')), findsNothing);
      expect(find.byKey(const Key('volume-download-v3')), findsOneWidget);
      expect(find.text('EPUB'), findsOneWidget);
      final read = find.byKey(const Key('book-detail-read'));
      await tester.ensureVisible(read);
      await tester.tap(read);
      await tester.pumpAndSettle();
      expect(
        tester.widget<ReaderScreen>(find.byType(ReaderScreen)).bookId,
        'v3',
      );
      expect(find.byKey(const Key('open-libraries')), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        tester.widget<BookDetailScreen>(find.byType(BookDetailScreen)).id,
        'v3',
      );
      await tester.tap(find.byKey(const Key('detail-back')));
      await tester.pumpAndSettle();
      expect(find.byType(SeriesDetailScreen), findsOneWidget);
      expect(position.pixels, closeTo(before, 1));
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    });
  }

  testWidgets('ebook grid opens a detail that survives resize at 200% text', (
    tester,
  ) async {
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
    final tile = find.byKey(const ValueKey('volume-tile-v4'));
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(
      tester.widget<BookDetailScreen>(find.byType(BookDetailScreen)).id,
      'v4',
    );
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(
      tester.widget<BookDetailScreen>(find.byType(BookDetailScreen)).id,
      'v4',
    );
    expect(find.byType(ReaderScreen), findsNothing);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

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
      final position = tester.state<ScrollableState>(mainScroll()).position;
      position.jumpTo(500);
      await tester.pumpAndSettle();
      final rebuilt = <Key?>[];
      final previous = debugOnRebuildDirtyWidget;
      // Elements that exist now; later first builds of rows entering the
      // cache extent are not rebuilds.
      final existing = find.byType(VolumeRow).evaluate().toSet();
      debugOnRebuildDirtyWidget = (element, _) {
        if (existing.contains(element)) rebuilt.add(element.widget.key);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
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
          await showAbout(tester);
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
    await showAbout(tester);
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
    for (final text in ['Penciller', 'Artist Name', 'Publisher']) {
      expect(
        find.descendant(of: facts, matching: find.text(text)),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets('many genres stay on one scrolling line', (tester) async {
    const names = [
      'Action',
      'Drama',
      'Mystery',
      'Mature',
      'Shounen',
      'Supernatural',
      'Horror',
      'Psychological',
      'Tragedy',
      'Comedy',
    ];
    final harness = await openSeries(tester, genres: names);
    await showAbout(tester);
    final row = find.byKey(const Key('series-genres'));
    // One 36 dp pill plus its touch padding, however many genres there are.
    expect(tester.getSize(row).height, lessThanOrEqualTo(48));
    final first = tester.getTopLeft(find.byKey(const ValueKey('genre-Action')));
    final last = find.byKey(const ValueKey('genre-Comedy'));
    expect(
      tester.getTopLeft(last).dx,
      greaterThan(tester.view.physicalSize.width),
      reason: 'the tail is scrolled out of view',
    );
    await tester.drag(row, const Offset(-3000, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(last).dy, first.dy);
    expect(tester.getTopRight(last).dx, lessThanOrEqualTo(390));
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(find.byType(CatalogueScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets('a series never shows a Type fact', (tester) async {
    final harness = await openSeries(tester, readingDirection: 'RIGHT_TO_LEFT');
    await showAbout(tester);
    final facts = find.byKey(const Key('series-key-facts'));
    for (final text in ['Type', 'Manga', 'Comic', 'Webtoon']) {
      expect(
        find.descendant(of: facts, matching: find.text(text)),
        findsNothing,
      );
    }
    await harness.close(tester);
  });

  testWidgets('the synopsis is shown in full without a disclosure', (
    tester,
  ) async {
    final harness = await openSeries(tester);
    await showAbout(tester);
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
          .getBottomLeft(find.byKey(const Key('detail-back')))
          .dy;
      expect(
        tester.getTopLeft(find.byKey(const Key('series-title'))).dy,
        greaterThan(band),
      );
      expect(find.byType(VolumeFloatingTools), findsNothing);
      // Scrolling the volume pane keeps the About pane and toolbar fixed.
      final title = tester.getTopLeft(find.byKey(const Key('series-title')));
      final options = find.byKey(const Key('volume-options'));
      final toolbar = tester.getRect(options);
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
      expect(tester.getRect(options), toolbar);
      expect(position.pixels, greaterThan(0));
      // View controls remain accessible after both list and grid scrolling.
      await tapVolumeOption(tester, 'volume-view');
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('series-volumes-pane')),
        const Offset(0, -250),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(options), toolbar);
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
        expect(find.byKey(const Key('volume-jump')), findsNothing);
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
