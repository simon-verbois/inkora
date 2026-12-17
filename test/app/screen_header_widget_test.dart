import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/widgets/ink_screen_header.dart';
import 'package:inkora/app/widgets/inkora_widgets.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/presentation/book_cover.dart';
import 'package:inkora/features/library/presentation/catalogue_detail_screen.dart';
import 'package:inkora/features/library/presentation/series_header.dart';
import 'package:material_ui/material_ui.dart';

import '../support/catalogue_fakes.dart';
import '../support/ui_harness.dart';

const _phone = Size(390, 844);
const _tabletLandscape = Size(1280, 800);
const _tabletPortrait = Size(800, 1280);

List<CatalogueItem> _catalogue() => [
  entry('library-a', kind: CatalogueKind.library, title: 'Manga shelf'),
  entry('series-a', kind: CatalogueKind.series, title: 'Moonlit District'),
  for (var i = 0; i < 40; i++)
    entry(
      'book-$i',
      title: 'Volume ${i.toString().padLeft(3, '0')}',
      number: i.toDouble(),
    ),
  entry(
    'collection-a',
    kind: CatalogueKind.collection,
    title: 'Favourite shelf',
    members: const ['series-a'],
  ),
  entry(
    'readlist-a',
    kind: CatalogueKind.readlist,
    title: 'Summer list',
    members: const ['book-0'],
  ),
];

Future<UiHarness> _mount(
  WidgetTester tester,
  Size size, {
  double statusBar = 24,
  List<CatalogueItem>? catalogue,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(top: statusBar, bottom: 16);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPadding);
  final harness = await UiHarness.create(
    tester,
    resumeEntries: const [],
    catalogue: catalogue ?? _catalogue(),
  );
  addTearDown(() => harness.close(tester));
  await harness.mount(tester);
  return harness;
}

void main() {
  testWidgets('short narrow landscape keeps bar controls reachable', (
    tester,
  ) async {
    final harness = await _mount(tester, const Size(320, 240));
    // Destinations, search and filters sit in the bottom bar at every size.
    for (final key in const [
      Key('open-downloads'),
      Key('open-downloads'),
      Key('reading-history-action'),
      Key('open-search'),
      Key('catalogue-floating-filters'),
    ]) {
      expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
    }
    await tester.tap(find.byKey(const Key('open-search')));
    await tester.pumpAndSettle();
    final bounds = tester.getRect(find.byType(TextField));
    expect(bounds.width, greaterThanOrEqualTo(48));
    expect(bounds.left, greaterThanOrEqualTo(0));
    expect(bounds.right, lessThanOrEqualTo(320));
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  for (final size in [
    const Size(375, 844),
    const Size(844, 390),
    _tabletPortrait,
    _tabletLandscape,
  ]) {
    testWidgets(
      'the search bar floats centred at the top and survives rotation $size',
      (tester) async {
        final harness = await _mount(tester, size);
        final downloads = find.byKey(const Key('open-downloads'));
        // Home has no header at all: no wordmark and no profile button.
        expect(find.byType(InkScreenHeader), findsNothing);
        expect(find.byType(InkoraWordmark), findsNothing);
        expect(find.byKey(const Key('reading-history-action')), findsOneWidget);
        expect(downloads.hitTestable(), findsOneWidget);
        await tester.tap(find.byKey(const Key('open-search')));
        await tester.pumpAndSettle();
        final field = find.byType(TextField);
        final fieldState = tester.state(field);
        final bar = tester.getRect(find.byKey(const Key('search-overlay')));
        // A frameless field sits centred at the top, below the status bar, over
        // a dimmed veil; only its button lives in the bottom bar.
        expect(bar.width, lessThanOrEqualTo(640));
        expect(bar.left, greaterThanOrEqualTo(0));
        expect(bar.right, lessThanOrEqualTo(size.width));
        expect(bar.center.dx, closeTo(size.width / 2, 0.5));
        expect(bar.top, 24 + 8);
        await tester.enterText(field, 'Moon');
        await tester.pumpAndSettle();
        final focus = tester.widget<TextField>(field).focusNode!;
        tester.view.physicalSize = Size(size.height, size.width);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).controller!.text, 'Moon');
        expect(tester.state(field), same(fieldState));
        expect(focus.hasFocus, true);
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(tester.state(field), same(fieldState));
        expect(focus.hasFocus, true);
        await tester.tap(find.byKey(const Key('close-search')));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(downloads.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }

  testWidgets('results list inside the search card over the dimmed veil', (
    tester,
  ) async {
    final harness = await _mount(tester, _phone);
    await tester.tap(find.byKey(const Key('open-search')));
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byKey(const Key('search-results')), findsNothing);
    await tester.enterText(find.byKey(const Key('expanded-search')), 'Moon');
    await tester.pumpAndSettle();
    // Still in the overlay: the veil stays and the matches are in the card.
    expect(find.byType(BackdropFilter), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('search-overlay')),
        matching: find.byKey(const Key('search-results')),
      ),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(10, 800));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets('system Back closes the search overlay before leaving', (
    tester,
  ) async {
    final harness = await _mount(tester, _phone);
    await tester.tap(find.byKey(const Key('open-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Moon');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(
      find.byKey(const Key('open-downloads')).hitTestable(),
      findsOneWidget,
    );
    await harness.close(tester);
  });

  for (final size in [_phone, _tabletLandscape, _tabletPortrait]) {
    final wideSeries = size.width >= 840;
    final wideSettings = size.width >= 800;

    testWidgets('only secondary pages have a header, at $size', (tester) async {
      final harness = await _mount(tester, size);
      final router = harness.container.read(routerProvider);
      final wordmarks = find.byType(InkoraWordmark);
      final headers = find.byType(InkScreenHeader);
      final floating = find.byType(InkFloatingHeader);

      // Home: no header and no brand band; the bottom bar navigates.
      expect(wordmarks, findsNothing);
      expect(headers, findsNothing);

      Future<void> check(
        String location, {
        String? title,
        bool push = false,
        bool header = false,
      }) async {
        if (push) {
          unawaited(router.push<void>(location));
        } else {
          router.go(location);
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: location);
        expect(wordmarks, findsNothing);
        expect(floating, findsNothing, reason: location);
        expect(headers, header ? findsOneWidget : findsNothing);
        if (title != null && !header) {
          expect(
            find.descendant(
              of: find.byKey(const Key('settings-pane-title')),
              matching: find.text(title),
            ),
            findsOneWidget,
            reason: location,
          );
        }
        if (header) {
          expect(find.byType(BackButton), findsOneWidget, reason: location);
          // The header consumes the status bar inset itself.
          expect(tester.getTopLeft(headers).dy, 24, reason: location);
          if (title != null) {
            expect(
              find.descendant(of: headers, matching: find.text(title)),
              findsOneWidget,
              reason: location,
            );
          }
        } else {
          expect(
            find.byType(BackButton),
            title != null ? findsOneWidget : findsNothing,
            reason: location,
          );
        }
      }

      await check('/history');
      await check('/downloads');
      await check(
        '/catalogue/series?library=library-a',
        title: 'Books',
        push: true,
        header: true,
      );
      await check(
        '/downloads/series/series-a',
        title: 'Downloaded volumes',
        push: true,
        header: true,
      );
      await check('/settings');
      for (final (path, title) in [
        ('/settings/language', 'Language'),
        ('/settings/servers', 'Servers and account'),
        ('/settings/library-defaults/library-a', 'Manga shelf'),
      ]) {
        await check(path, title: title);
        if (wideSettings) {
          expect(find.byKey(const Key('settings-sidebar')), findsOneWidget);
        }
      }
      await harness.close(tester);
    });

    testWidgets('all detail kinds use the floating Back bubble at $size', (
      tester,
    ) async {
      final harness = await _mount(tester, size);
      final router = harness.container.read(routerProvider);
      for (final location in [
        '/catalogue/series/series-a',
        '/catalogue/book/book-0',
        '/catalogue/library/library-a',
        '/catalogue/collection/collection-a',
        '/catalogue/readlist/readlist-a',
      ]) {
        unawaited(router.push<void>(location));
        await tester.pumpAndSettle();
        expect(find.byType(InkFloatingHeader), findsOneWidget);
        expect(find.byType(InkScreenHeader), findsNothing, reason: location);
        expect(find.byType(InkoraWordmark), findsNothing);
        final back = find.byKey(const Key('floating-header-back'));
        expect(tester.getSize(back).shortestSide, greaterThanOrEqualTo(48));
        // Safe area + margin above the bubble, in every orientation.
        expect(tester.getTopLeft(back).dy, 24 + 8, reason: location);
        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(find.byType(CatalogueDetailScreen), findsNothing);
        expect(router.routeInformationProvider.value.uri.path, '/');
      }
      await harness.close(tester);
    });

    testWidgets(
      'series content starts below the bubble at rest and while scrolling at $size',
      (tester) async {
        final harness = await _mount(tester, size);
        unawaited(
          harness.container
              .read(routerProvider)
              .push<void>('/catalogue/series/series-a'),
        );
        await tester.pumpAndSettle();
        final back = find.byKey(const Key('floating-header-back'));
        final bubble = tester.getRect(back);
        final inset = 24 + InkFloatingHeader.barExtent;
        expect(bubble.bottom + 8, inset);
        final hero = find.byType(SeriesHero);
        final read = find.byKey(const Key('detail-read'));
        if (wideSeries) {
          expect(tester.getTopLeft(hero).dy, 0);
          final cover = find.descendant(
            of: hero,
            matching: find.byType(BookCover),
          );
          expect(tester.getTopLeft(cover).dy, greaterThanOrEqualTo(inset));
          expect(tester.getTopLeft(find.byType(SeriesBackdrop)).dy, 0);
          expect(
            tester.getTopLeft(find.byKey(const Key('series-pane-divider'))).dy,
            0,
          );
        } else {
          expect(tester.getTopLeft(hero).dy, greaterThanOrEqualTo(inset));
          // Artwork reaches behind the status bar and Back band; content
          // keeps its own clipped viewport below the controls.
          expect(tester.getTopLeft(find.byType(SeriesBackdrop)).dy, 0);
          final band = tester.widget<DecoratedBox>(
            find.byKey(const Key('floating-header-rest')),
          );
          expect((band.decoration as BoxDecoration).color, Colors.transparent);
        }
        if (wideSeries) {
          final pane = find.byKey(const Key('series-volumes-pane'));
          expect(tester.getTopLeft(pane).dy, 24);
          expect(find.byKey(const Key('floating-header-rest')), findsNothing);
          await tester.tap(back);
          await tester.pumpAndSettle();
          await harness.close(tester);
          return;
        }
        expect(find.byKey(const Key('floating-header-rest')), findsOneWidget);
        // Wide windows have two panes; the About pane drives the header.
        final viewport = find
            .descendant(
              of: find.byType(CatalogueDetailScreen),
              matching: find.byType(CustomScrollView),
            )
            .first;
        // The scroll viewport itself starts below the bubble band, so no
        // content can be painted or hit under the bubble at any offset.
        expect(tester.getTopLeft(viewport).dy, greaterThanOrEqualTo(inset));
        final scroll = tester.state<ScrollableState>(
          find
              .descendant(of: viewport, matching: find.byType(Scrollable))
              .first,
        );
        for (final offset in [1.0, 20.0, 47.0]) {
          scroll.position.jumpTo(offset);
          await tester.pump();
          expect(
            find.byKey(const Key('floating-header-scrolled')),
            findsOneWidget,
          );
        }
        // Between crossings the bar is not rebuilt (same widget instance).
        final scrolledBar = tester.widget(
          find.byKey(const Key('floating-header-scrolled')),
        );
        scroll.position.jumpTo(30);
        await tester.pump();
        expect(
          tester.widget(find.byKey(const Key('floating-header-scrolled'))),
          same(scrolledBar),
        );
        expect(find.byKey(const Key('floating-header-title')), findsNothing);
        scroll.position.jumpTo(48);
        await tester.pump();
        final titled = find.byKey(const Key('floating-header-titled'));
        expect(titled, findsOneWidget);
        expect(
          find.descendant(of: titled, matching: find.text('Moonlit District')),
          findsOneWidget,
        );
        final titledBar = tester.widget(titled);
        for (final offset in [120.0, 260.0]) {
          scroll.position.jumpTo(offset);
          await tester.pump();
          expect(tester.widget(titled), same(titledBar));
        }
        // The Continue/Start button scrolled up never overlaps the bubble:
        // the bubble stays on top for hits, and revealing it lands below.
        expect(tester.getTopLeft(back).dy, bubble.top);
        expect(back.hitTestable(), findsOneWidget);
        scroll.position.jumpTo(80);
        await tester.pump();
        await tester.ensureVisible(read);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(read).dy, greaterThanOrEqualTo(inset));
        expect(read.hitTestable(), findsOneWidget);
        scroll.position.jumpTo(0);
        await tester.pump();
        expect(find.byKey(const Key('floating-header-rest')), findsOneWidget);
        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(find.byType(CatalogueDetailScreen), findsNothing);
        await harness.close(tester);
      },
    );
  }

  testWidgets('Home bottom bar stays fixed while scrolling', (tester) async {
    final harness = await _mount(
      tester,
      _phone,
      catalogue: [
        for (var i = 0; i < 60; i++)
          entry('series-$i', kind: CatalogueKind.series, title: 'Series $i'),
      ],
    );
    final tools = find.byKey(
      const Key('catalogue-floating-actions'),
      skipOffstage: false,
    );
    final search = find.byKey(const Key('open-search'));
    final history = find.byKey(const Key('reading-history-action'));
    expect(find.byType(InkScreenHeader), findsNothing);
    expect(find.descendant(of: tools, matching: search), findsOneWidget);
    final searchRect = tester.getRect(search);
    final historyRect = tester.getRect(history);
    final scroll = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    for (final offset in [1.0, 20.0, 200.0, 600.0]) {
      scroll.position.jumpTo(offset);
      await tester.pump();
      expect(history.hitTestable(), findsOneWidget);
      expect(search.hitTestable(), findsOneWidget);
      expect(tester.getRect(search), searchRect);
      expect(tester.getRect(history), historyRect);
      expect(tools, findsOneWidget);
      expect(find.byKey(const Key('catalogue-tools')), findsNothing);
    }
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      true,
    );
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });
}
