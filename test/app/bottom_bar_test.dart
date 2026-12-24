import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inkora/app/theme/inkora_motion.dart';
import 'package:inkora/app/widgets/ink_bottom_bar.dart';
import 'package:inkora/app/widgets/inkora_widgets.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../support/accessibility.dart';
import '../support/catalogue_fakes.dart';
import '../support/home_navigation.dart';
import '../support/ui_harness.dart';

Future<UiHarness> mount(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double scale = 1,
  bool reduceMotion = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = await UiHarness.create(
    tester,
    preferences: UiPreferences(reduceMotion: reduceMotion),
    resumeEntries: const [],
    catalogue: [
      entry('library-a', kind: CatalogueKind.library, title: 'Manga shelf'),
      entry('library-b', kind: CatalogueKind.library, title: 'Comic shelf'),
      for (var i = 0; i < 40; i++)
        entry(
          'series-$i',
          kind: CatalogueKind.series,
          title: 'Series ${i.toString().padLeft(3, '0')}',
        ),
    ],
  );
  await harness.mount(tester, textScale: scale);
  return harness;
}

GoRouter routerOf(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byKey(const ValueKey('shell-pages'))));

const _destinationKeys = [
  Key('open-libraries'),
  Key('open-home'),
  ValueKey('open-downloads'),
  Key('open-settings'),
];

double viewportOffset(WidgetTester tester) {
  final current = find
      .byKey(const Key('navigation-incoming-viewport'))
      .evaluate()
      .singleWhere((element) => ModalRoute.of(element)?.isCurrent == true);
  return (current.widget as FractionalTranslation).translation.dx;
}

void main() {
  group('Material bottom bar', () {
    testWidgets('shows the destinations, search and section chips on Home', (
      tester,
    ) async {
      final harness = await mount(tester);
      final positions = [
        for (final key in _destinationKeys)
          tester.getCenter(find.byKey(key)).dx,
      ];
      expect(positions, orderedEquals([...positions]..sort()));
      expect(find.byKey(const Key('open-search')), findsOneWidget);
      // Home lists Komga's sections behind chips; the catalogue and its
      // filters belong to each library page.
      expect(find.byKey(const Key('home-filter-all')), findsOneWidget);
      expect(find.byKey(const Key('home-filter-keepReading')), findsOneWidget);
      expect(find.byKey(const Key('catalogue-floating-filters')), findsNothing);
      expect(find.byKey(const Key('home-menu')), findsNothing);
      expect(find.byType(InkoraWordmark), findsOneWidget);
      // History sits in the toolbar, not in the bottom bar.
      expect(
        find.descendant(
          of: find.byKey(const Key('home-header')),
          matching: find.byKey(const Key('reading-history-action')),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('catalogue-floating-library')), findsNothing);
      expect(find.text('Offline'), findsOneWidget);
      expect(find.byType(InkNavigationBar), findsOneWidget);
      await harness.close(tester);
    });

    testWidgets('destinations navigate and stay selected', (tester) async {
      final harness = await mount(tester);
      await tester.tap(find.byKey(const ValueKey('open-downloads')));
      await tester.pumpAndSettle();
      expect(
        routerOf(tester).routeInformationProvider.value.uri.path,
        '/downloads',
      );
      // Downloads owns its own search and filters in the same bar.
      expect(find.byKey(const Key('downloads-filters')), findsOneWidget);
      expect(find.byKey(const Key('open-search')), findsOneWidget);
      await tester.tap(find.byKey(const Key('open-home')));
      await tester.pumpAndSettle();
      expect(routerOf(tester).routeInformationProvider.value.uri.path, '/');
      expect(find.byKey(const Key('home-filter-all')), findsOneWidget);
      await harness.close(tester);
    });

    testWidgets('the search button opens the search bar', (tester) async {
      final harness = await mount(tester);
      await tester.tap(find.byKey(const Key('open-search')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('expanded-search')), findsOneWidget);
      await harness.close(tester);
    });

    testWidgets('the library drawer opens a dedicated library page', (
      tester,
    ) async {
      final harness = await mount(tester);
      await openLibraryChoice(tester);
      expect(find.text('All libraries'), findsNothing);
      await tester.tap(find.byKey(const Key('library-choice-library-a')));
      await tester.pump();
      await tester.pump(InkoraMotion.navigationIndicator ~/ 2);
      expect(viewportOffset(tester), inExclusiveRange(-1, 0));
      await tester.pumpAndSettle();
      expect(routerOf(tester).state.uri.path, '/library/library-a');
      expect(find.text('Manga shelf'), findsOneWidget);
      await tester.tap(find.byKey(const Key('open-home')));
      await tester.pump();
      await tester.pump(InkoraMotion.navigationIndicator ~/ 2);
      expect(viewportOffset(tester), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(routerOf(tester).state.uri.path, '/');
      await harness.close(tester);
    });

    testWidgets('moving between two libraries fades instead of sliding', (
      tester,
    ) async {
      final harness = await mount(tester);
      await openLibraryChoice(tester);
      await tester.tap(find.byKey(const Key('library-choice-library-a')));
      await tester.pumpAndSettle();
      await openLibraryChoice(tester);
      await tester.tap(find.byKey(const Key('library-choice-library-b')));
      await tester.pump();
      await tester.pump(InkoraMotion.fast ~/ 2);
      expect(viewportOffset(tester), 0);
      await tester.pumpAndSettle();
      expect(routerOf(tester).state.uri.path, '/library/library-b');
      expect(find.text('Comic shelf'), findsOneWidget);
      await harness.close(tester);
    });

    testWidgets('Settings slides in from the right and out to the left', (
      tester,
    ) async {
      final harness = await mount(tester);
      await tester.tap(find.byKey(const Key('open-settings')));
      await tester.pump();
      await tester.pump(InkoraMotion.navigationIndicator ~/ 2);
      expect(viewportOffset(tester), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(routerOf(tester).state.uri.path, '/settings');
      await tester.tap(find.byKey(const ValueKey('open-downloads')));
      await tester.pump();
      await tester.pump(InkoraMotion.navigationIndicator ~/ 2);
      expect(viewportOffset(tester), inExclusiveRange(-1, 0));
      await tester.pumpAndSettle();
      expect(routerOf(tester).state.uri.path, '/downloads');
      await harness.close(tester);
    });

    testWidgets('hides while the keyboard is open', (tester) async {
      final harness = await mount(tester);
      expect(find.byKey(const ValueKey('open-downloads')), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      expect(find.byKey(const ValueKey('open-downloads')), findsNothing);
      tester.view.resetViewInsets();
      await tester.pump();
      expect(find.byKey(const ValueKey('open-downloads')), findsOneWidget);
      await harness.close(tester);
    });

    testWidgets('Settings keeps the bar, with its search beside it', (
      tester,
    ) async {
      final harness = await mount(tester);
      await openSettings(tester);
      expect(
        routerOf(tester).routeInformationProvider.value.uri.path,
        '/settings',
      );
      // The three destinations stay; filters belong to other pages; no Back.
      for (final key in _destinationKeys) {
        expect(find.byKey(key), findsOneWidget);
      }
      expect(find.byKey(const Key('catalogue-floating-filters')), findsNothing);
      expect(find.byType(BackButton), findsNothing);
      // Search sits at the top right of the toolbar, as on Home: there is no
      // floating button above the bar.
      final search = tester.getRect(
        find.byKey(const Key('settings-search-toggle')),
      );
      final header = tester.getRect(find.byKey(const Key('settings-header')));
      expect(search.right, lessThanOrEqualTo(header.right));
      expect(search.bottom, lessThanOrEqualTo(header.bottom));
      expect(find.byKey(const Key('catalogue-floating-actions')), findsNothing);
      // A section has no search but keeps the bar; Back returns to Home.
      unawaited(routerOf(tester).push<void>('/settings/appearance'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-search-toggle')), findsNothing);
      expect(find.byKey(const ValueKey('open-downloads')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        routerOf(tester).routerDelegate.currentConfiguration.uri.path,
        '/',
      );
      expect(find.byKey(const ValueKey('open-downloads')), findsOneWidget);
      await openAbout(tester);
      expect(find.byKey(const Key('about-licenses')), findsOneWidget);
      expect(find.byKey(const ValueKey('open-downloads')), findsOneWidget);
      await harness.close(tester);
    });

    testWidgets('stays available on series details', (tester) async {
      final harness = await mount(tester);
      routerOf(tester).go('/catalogue/series/series-1');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('open-downloads')), findsOneWidget);
      routerOf(tester).go('/');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('open-downloads')), findsOneWidget);
      await harness.close(tester);
    });

    testWidgets('meets tap target and contrast guidelines', (tester) async {
      final harness = await mount(tester);
      routerOf(tester).go('/downloads');
      await tester.pumpAndSettle();
      // Downloads is short, so nothing scrolls under the bar and its own
      // contrast can be sampled.
      await expectAccessibilityGuidelines(tester, barInContrast: true);
      await harness.close(tester);
    });

    testWidgets('fits 320 dp wide windows at large text', (tester) async {
      final harness = await mount(
        tester,
        size: const Size(320, 640),
        scale: 1.3,
      );
      expect(tester.takeException(), isNull);
      for (final key in _destinationKeys) {
        expect(find.byKey(key), findsOneWidget);
        final rect = tester.getRect(find.byKey(key));
        expect(rect.height, greaterThanOrEqualTo(48));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(320));
      }
      await harness.close(tester);
    });
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'indicator animates without moving the bar (reduced=$reduced)',
      (tester) async {
        final harness = await mount(tester, reduceMotion: reduced);
        final bar = find.byType(InkNavigationBar);
        final bounds = tester.getRect(bar);
        final element = tester.element(bar);
        Finder indicator(String name) =>
            find.byKey(ValueKey('nav-indicator-$name'));
        double width(String name) => tester.getSize(indicator(name)).width;
        double opacity(String name) =>
            (tester.widget<DecoratedBox>(indicator(name)).decoration
                    as ShapeDecoration)
                .color!
                .a;
        final header = find.byKey(const Key('home-header'));
        final headerBounds = tester.getRect(header);
        expect(width('home'), 64);
        expect(width('downloads'), 28);
        expect(opacity('home'), 1);
        expect(opacity('downloads'), 0);
        await tester.tap(find.byKey(const ValueKey('open-downloads')));
        await tester.pump();
        await tester.pump(InkoraMotion.navigationIndicator ~/ 2);
        expect(tester.element(bar), same(element));
        expect(tester.getRect(bar), bounds);
        if (reduced) {
          expect(width('home'), 28);
          expect(width('downloads'), 64);
          expect(viewportOffset(tester), 0);
        } else {
          expect(width('home'), closeTo(46, .1));
          // The incoming toolbar slides in with its page instead of sitting
          // still above the moving body.
          expect(
            tester.getTopLeft(find.byKey(const Key('downloads-header'))).dx,
            greaterThan(0),
          );
          // The outgoing page keeps its full height under the fixed toolbar:
          // its snapshot is neither squeezed nor shifted below the new header.
          final snapshot = find.byType(RawImage);
          expect(snapshot, findsOneWidget);
          expect(
            tester.getSize(snapshot).height,
            closeTo(
              tester.getSize(find.byKey(const ValueKey('shell-pages'))).height -
                  tester.getSize(bar).height,
              1,
            ),
          );
          expect(width('downloads'), closeTo(46, .1));
          expect(opacity('home'), closeTo(.5, .01));
          expect(opacity('downloads'), closeTo(.5, .01));
          expect(viewportOffset(tester), inExclusiveRange(0, 1));
        }
        await tester.pumpAndSettle();
        expect(viewportOffset(tester), 0);
        expect(width('downloads'), 64);
        await tester.tap(find.byKey(const Key('open-home')));
        await tester.pump();
        await tester.pump(InkoraMotion.navigationIndicator ~/ 2);
        expect(viewportOffset(tester), reduced ? 0 : inExclusiveRange(-1, 0));
        // The toolbar travels with its page; reduced motion keeps it in place.
        if (reduced) {
          expect(tester.getRect(header), headerBounds);
        } else {
          expect(tester.getRect(header).left, lessThan(0));
        }
        await tester.pumpAndSettle();
        expect(tester.getRect(header), headerBounds);
        expect(tester.getRect(bar), bounds);
        expect(width('home'), 64);
        await harness.close(tester);
      },
    );

    testWidgets('library drawer follows reduced motion ($reduced)', (
      tester,
    ) async {
      final harness = await mount(tester, reduceMotion: reduced);
      await tester.tap(find.byKey(const Key('open-libraries')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final row = find.byKey(const Key('library-choice-library-a'));
      final route = ModalRoute.of(tester.element(row))!;
      expect(
        route.animation!.status,
        reduced ? AnimationStatus.completed : AnimationStatus.forward,
      );
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pump();
      if (!reduced) {
        expect(route.animation!.status, AnimationStatus.reverse);
      }
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      expect(routerOf(tester).state.uri.path, '/');
      await harness.close(tester);
    });
  }

  testWidgets('Appearance offers Material navigation without a style picker', (
    tester,
  ) async {
    final harness = await mount(tester);
    routerOf(tester).go('/settings/appearance');
    await tester.pumpAndSettle();
    expect(find.byType(InkNavigationBar), findsOneWidget);
    expect(find.byKey(const Key('navigation-bar-style')), findsNothing);
    await harness.close(tester);
  });
}
