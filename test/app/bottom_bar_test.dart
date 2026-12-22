import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inkora/app/theme/inkora_motion.dart';
import 'package:inkora/app/widgets/ink_bottom_bar.dart';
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
  bool floating = true,
  double scale = 1,
  bool reduceMotion = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = await UiHarness.create(
    tester,
    preferences: UiPreferences(
      floatingNavigation: floating,
      reduceMotion: reduceMotion,
    ),
    resumeEntries: const [],
    catalogue: [
      entry('library-a', kind: CatalogueKind.library, title: 'Manga shelf'),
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
  ValueKey('open-downloads'),
  Key('open-home'),
  Key('open-favorites'),
];

void main() {
  for (final floating in [true, false]) {
    final style = floating ? 'floating' : 'attached';
    group('$style bottom bar', () {
      testWidgets('shows the four destinations, search and filters on Home', (
        tester,
      ) async {
        final harness = await mount(tester, floating: floating);
        for (final key in _destinationKeys) {
          expect(find.byKey(key), findsOneWidget);
        }
        expect(find.byKey(const Key('open-search')), findsOneWidget);
        expect(
          find.byKey(const Key('catalogue-floating-filters')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('home-menu')), findsOneWidget);
        expect(
          find.byKey(const Key('catalogue-floating-library')),
          findsNothing,
        );
        // Labels are visible in the attached style only.
        expect(find.text('Offline'), floating ? findsNothing : findsOneWidget);
        expect(find.byType(InkAttachedBar).evaluate().isNotEmpty, !floating);
        expect(find.byType(InkFloatingBar).evaluate().isNotEmpty, floating);
        await harness.close(tester);
      });

      testWidgets('destinations navigate and stay selected', (tester) async {
        final harness = await mount(tester, floating: floating);
        await tester.tap(find.byKey(const Key('open-favorites')));
        await tester.pumpAndSettle();
        expect(
          routerOf(tester).routeInformationProvider.value.uri.path,
          '/favorites',
        );
        // The bar remains on another primary destination, without extra actions.
        expect(find.byKey(const ValueKey('open-downloads')), findsOneWidget);
        expect(
          find.byKey(const Key('catalogue-floating-filters')),
          findsNothing,
        );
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
        expect(
          find.byKey(const Key('catalogue-floating-filters')),
          findsOneWidget,
        );
        await harness.close(tester);
      });

      testWidgets('the search button opens the search bar', (tester) async {
        final harness = await mount(tester, floating: floating);
        await tester.tap(find.byKey(const Key('open-search')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('expanded-search')), findsOneWidget);
        await harness.close(tester);
      });

      testWidgets('the library drawer opens a dedicated library page', (
        tester,
      ) async {
        final harness = await mount(tester, floating: floating);
        await openLibraryChoice(tester);
        expect(find.text('All libraries'), findsNothing);
        await tester.tap(find.byKey(const Key('library-choice-library-a')));
        await tester.pumpAndSettle();
        expect(routerOf(tester).state.uri.path, '/library/library-a');
        expect(find.text('Manga shelf'), findsOneWidget);
        await tester.tap(find.byKey(const Key('open-home')));
        await tester.pumpAndSettle();
        expect(routerOf(tester).state.uri.path, '/');
        await harness.close(tester);
      });

      testWidgets('hides while the keyboard is open', (tester) async {
        final harness = await mount(tester, floating: floating);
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
        final harness = await mount(tester, floating: floating);
        await openSettings(tester);
        expect(
          routerOf(tester).routeInformationProvider.value.uri.path,
          '/settings',
        );
        // The four destinations stay; filters belong to other pages; no Back.
        for (final key in _destinationKeys) {
          expect(find.byKey(key), findsOneWidget);
        }
        expect(
          find.byKey(const Key('catalogue-floating-filters')),
          findsNothing,
        );
        expect(find.byType(BackButton), findsNothing);
        final search = tester.getRect(
          find.byKey(const Key('settings-search-toggle')),
        );
        final size = tester.view.physicalSize;
        expect(search.bottom, lessThanOrEqualTo(size.height - 16));
        // Alone, search is the page's main action: the rounded square at the
        // end, not the round secondary button.
        expect(search.right, closeTo(size.width - 16, .5));
        final material = tester.widget<Material>(
          find
              .ancestor(
                of: find.byKey(const Key('settings-search-toggle')),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(material.shape, isA<RoundedRectangleBorder>());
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
        final harness = await mount(tester, floating: floating);
        routerOf(tester).go('/catalogue/series/series-1');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('open-downloads')), findsOneWidget);
        routerOf(tester).go('/');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('open-downloads')), findsOneWidget);
        await harness.close(tester);
      });

      testWidgets('meets tap target and contrast guidelines', (tester) async {
        final harness = await mount(tester, floating: floating);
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
          floating: floating,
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
  }

  testWidgets('favorites can be saved and removed from the cover menu', (
    tester,
  ) async {
    final harness = await mount(tester, floating: false);
    await tester.longPress(find.text('Series 000'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to favorites'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-favorites')));
    await tester.pumpAndSettle();
    expect(find.text('Series 000'), findsOneWidget);
    await tester.longPress(find.text('Series 000'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from favorites'));
    await tester.pumpAndSettle();
    expect(find.text('No favorites yet'), findsOneWidget);
    await harness.close(tester);
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'indicator animates without moving the bar (reduced=$reduced)',
      (tester) async {
        final harness = await mount(
          tester,
          floating: false,
          reduceMotion: reduced,
        );
        final bar = find.byType(InkAttachedBar);
        final bounds = tester.getRect(bar);
        final element = tester.element(bar);
        double opacity(String name) {
          final container = find.byKey(ValueKey('nav-indicator-$name'));
          final painted = find.descendant(
            of: container,
            matching: find.byType(DecoratedBox),
          );
          return (tester.widget<DecoratedBox>(painted.first).decoration
                  as ShapeDecoration)
              .color!
              .a;
        }

        expect(opacity('home'), closeTo(.17, .01));
        expect(opacity('favorites'), 0);
        await tester.tap(find.byKey(const Key('open-favorites')));
        await tester.pump();
        await tester.pump(InkoraMotion.tab ~/ 2);
        expect(tester.element(bar), same(element));
        expect(tester.getRect(bar), bounds);
        if (reduced) {
          expect(opacity('home'), 0);
          expect(opacity('favorites'), closeTo(.17, .01));
        } else {
          expect(opacity('home'), inExclusiveRange(0, .17));
          expect(opacity('favorites'), inExclusiveRange(0, .17));
        }
        await tester.pumpAndSettle();
        expect(opacity('favorites'), closeTo(.17, .01));
        await tester.tap(find.byKey(const Key('open-home')));
        await tester.pumpAndSettle();
        expect(tester.getRect(bar), bounds);
        expect(opacity('home'), closeTo(.17, .01));
        await harness.close(tester);
      },
    );

    testWidgets('library drawer follows reduced motion ($reduced)', (
      tester,
    ) async {
      final harness = await mount(
        tester,
        floating: false,
        reduceMotion: reduced,
      );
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

  testWidgets('Appearance exposes the bar style, One UI first', (tester) async {
    final harness = await mount(tester);
    routerOf(tester).go('/settings/appearance');
    await tester.pumpAndSettle();
    final style = find.byKey(const Key('navigation-bar-style'));
    await tester.scrollUntilVisible(style, 300);
    expect(style, findsOneWidget);
    expect(find.text('One UI'), findsOneWidget);
    expect(find.text('Material'), findsOneWidget);
    await harness.close(tester);
  });
}
