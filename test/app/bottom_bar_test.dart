import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = await UiHarness.create(
    tester,
    preferences: UiPreferences(floatingNavigation: floating),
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
  Key('reading-history-action'),
  Key('open-settings'),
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
        // Home has no header: the library choice is in Filters.
        expect(find.byKey(const Key('home-menu')), findsNothing);
        expect(
          find.byKey(const Key('catalogue-floating-library')),
          findsNothing,
        );
        // Labels are visible in the attached style only.
        expect(
          find.text('Downloads'),
          floating ? findsNothing : findsOneWidget,
        );
        expect(find.byType(InkAttachedBar).evaluate().isNotEmpty, !floating);
        expect(find.byType(InkFloatingBar).evaluate().isNotEmpty, floating);
        await harness.close(tester);
      });

      testWidgets('destinations navigate and stay selected', (tester) async {
        final harness = await mount(tester, floating: floating);
        await tester.tap(find.byKey(const Key('reading-history-action')));
        await tester.pumpAndSettle();
        expect(
          routerOf(tester).routeInformationProvider.value.uri.path,
          '/history',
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
        await tester.tap(find.byKey(const Key('open-libraries')));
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

      testWidgets('the filters sheet also offers the library choice', (
        tester,
      ) async {
        final harness = await mount(tester, floating: floating);
        await tester.tap(find.byKey(const Key('catalogue-floating-filters')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('filters-library')), findsOneWidget);
        expect(find.text('All libraries'), findsWidgets);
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
        await tester.tap(find.byKey(const Key('open-settings')));
        await tester.pumpAndSettle();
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

      testWidgets('hides on detail pages', (tester) async {
        final harness = await mount(tester, floating: floating);
        routerOf(tester).go('/catalogue/series/series-1');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('open-downloads')), findsNothing);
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
