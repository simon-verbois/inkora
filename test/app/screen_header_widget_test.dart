import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/widgets/ink_screen_header.dart';
import 'package:inkora/app/widgets/inkora_widgets.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/catalogue_metadata.dart';
import 'package:inkora/features/library/presentation/catalogue_detail_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/catalogue_fakes.dart';
import '../support/ui_harness.dart';

const _phone = Size(390, 844);
const _tabletLandscape = Size(1280, 800);
const _tabletPortrait = Size(800, 1280);

List<CatalogueItem> _catalogue() => [
  entry('library-a', kind: CatalogueKind.library, title: 'Manga shelf'),
  entry('series-a', kind: CatalogueKind.series, title: 'Moonlit District'),
  const CatalogueItem(
    id: 'book-0',
    kind: CatalogueKind.book,
    title: 'Moonlit novel',
    libraryId: 'library-a',
    metadata: CatalogueMetadata(mediaType: 'application/epub+zip'),
  ),
  for (var i = 1; i < 40; i++)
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
    // The dock and the section chips remain usable in a short window.
    for (final key in const [
      Key('open-downloads'),
      Key('open-home'),
      Key('open-search'),
      Key('home-filter-all'),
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
        // Home's toolbar shows the wordmark beside its search button.
        expect(find.byType(InkScreenHeader), findsNothing);
        expect(find.byType(InkoraWordmark), findsOneWidget);
        expect(downloads.hitTestable(), findsOneWidget);
        await tester.tap(find.byKey(const Key('open-search')));
        await tester.pumpAndSettle();
        final field = find.byType(TextField);
        final fieldState = tester.state(field);
        final bar = tester.getRect(find.byKey(const Key('search-overlay')));
        // A frameless field sits centred at the top, below the status bar, over
        // a dimmed veil.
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

  testWidgets('typing a search leaves the page behind the card untouched', (
    tester,
  ) async {
    final harness = await _mount(tester, _phone);
    final grid = find.byKey(const Key('catalogue-grid'));
    final shelves = find.byWidgetPredicate(
      (w) => w.key.toString().contains('home-shelf-'),
      skipOffstage: false,
    );
    final before = shelves.evaluate().length;
    await tester.tap(find.byKey(const Key('open-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('expanded-search')), 'Moon');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('search-overlay')),
        matching: find.byKey(const Key('search-results')),
      ),
      findsOneWidget,
    );
    expect(grid, findsNothing);
    expect(shelves.evaluate().length, before);
    await harness.close(tester);
  });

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

    testWidgets('only secondary pages have a header, at $size', (tester) async {
      final harness = await _mount(tester, size);
      final router = harness.container.read(routerProvider);
      final wordmarks = find.byType(InkoraWordmark);
      final headers = find.byType(InkScreenHeader);
      final floating = find.byType(InkFloatingHeader);

      // Home: the toolbar carries the wordmark; the bottom bar navigates.
      expect(wordmarks, findsOneWidget);
      expect(headers, findsNothing);

      Future<void> check(
        String location, {
        String? title,
        bool push = false,
        bool header = false,
        bool back = false,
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
            title != null || back ? findsOneWidget : findsNothing,
            reason: location,
          );
        }
      }

      // Both carry Home's toolbar, no outlined header. History has Back at the
      // top left; Offline is a bar destination and has none.
      await check('/history', back: true);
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
      }
      await harness.close(tester);
    });

    testWidgets(
      'detail routes provide Back and the catalogue toolbar at $size',
      (tester) async {
        final harness = await _mount(tester, size);
        final router = harness.container.read(routerProvider);
        for (final (location, hasDock) in [
          ('/catalogue/series/series-a', true),
          ('/catalogue/book/book-0', true),
          ('/catalogue/library/library-a', false),
          ('/catalogue/collection/collection-a', false),
          ('/catalogue/readlist/readlist-a', false),
        ]) {
          unawaited(router.push<void>(location));
          await tester.pumpAndSettle();
          final back = find.byKey(
            Key(hasDock ? 'detail-back' : 'floating-header-back'),
          );
          expect(back.hitTestable(), findsOneWidget, reason: location);
          expect(
            find.byKey(const Key('open-libraries')),
            hasDock ? findsOneWidget : findsNothing,
          );
          expect(
            find.byType(InkFloatingHeader),
            hasDock ? findsNothing : findsOneWidget,
          );
          await tester.tap(back);
          await tester.pumpAndSettle();
          expect(find.byType(CatalogueDetailScreen), findsNothing);
          expect(router.routeInformationProvider.value.uri.path, '/');
        }
        await harness.close(tester);
      },
    );

    testWidgets('series toolbar and dock stay fixed while scrolling at $size', (
      tester,
    ) async {
      final harness = await _mount(tester, size);
      unawaited(
        harness.container
            .read(routerProvider)
            .push<void>('/catalogue/series/series-a'),
      );
      await tester.pumpAndSettle();
      final toolbar = find.byKey(const Key('catalogue-detail-toolbar'));
      final dock = find.byKey(const Key('open-libraries'));
      final barBounds = tester.getRect(toolbar);
      final dockBounds = tester.getRect(dock);
      // The compact toolbar covers the status area above the cover artwork.
      expect(barBounds.top, wideSeries ? 24 : 0);
      final viewport = find.byKey(
        wideSeries
            ? const Key('series-volumes-pane')
            : const ValueKey('series-series-a'),
      );
      // Compact series pages run under the toolbar; panes start below it.
      expect(
        tester.getTopLeft(viewport).dy,
        greaterThanOrEqualTo(wideSeries ? barBounds.bottom : 0),
      );
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: viewport, matching: find.byType(Scrollable)).first,
      );
      for (final offset in [20.0, 60.0, 120.0]) {
        scroll.position.jumpTo(offset);
        await tester.pumpAndSettle();
        expect(tester.getRect(toolbar), barBounds);
        expect(tester.getRect(dock), dockBounds);
        expect(
          find.byKey(const Key('detail-back')).hitTestable(),
          findsOneWidget,
        );
      }
      await harness.close(tester);
    });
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
    final tools = find.byKey(const Key('home-header'), skipOffstage: false);
    final search = find.byKey(const Key('open-search'));
    final downloads = find.byKey(const Key('open-downloads'));
    expect(find.byType(InkScreenHeader), findsNothing);
    expect(find.descendant(of: tools, matching: search), findsOneWidget);
    final searchRect = tester.getRect(search);
    final downloadsRect = tester.getRect(downloads);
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
      expect(downloads.hitTestable(), findsOneWidget);
      expect(search.hitTestable(), findsOneWidget);
      expect(tester.getRect(search), searchRect);
      expect(tester.getRect(downloads), downloadsRect);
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
