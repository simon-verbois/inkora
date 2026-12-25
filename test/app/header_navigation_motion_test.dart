import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/theme/inkora_motion.dart';
import 'package:inkora/app/theme/inkora_page_transitions.dart';
import 'package:inkora/features/library/presentation/catalogue_screen.dart';
import 'package:inkora/features/library/presentation/reading_history_screen.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/features/settings/presentation/settings_screen.dart';
import 'package:inkora/features/settings/presentation/settings_workspace.dart';
import 'package:inkora/offline/presentation/downloads_screen.dart';
import 'package:inkora/reader/presentation/reader_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/home_navigation.dart';
import '../support/ui_harness.dart';
import 'home_navigation_widget_test.dart' show backEvent;

const destinations = [
  (path: 'settings', key: 'open-settings', type: SettingsWorkspace),
  (path: 'downloads', key: 'open-downloads', type: DownloadsScreen),
  (path: 'history', key: 'reading-history-action', type: ReadingHistoryScreen),
];

Future<UiHarness> mount(
  WidgetTester tester,
  Size size, {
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
  );
  addTearDown(() => harness.close(tester));
  await harness.mount(tester);
  return harness;
}

void main() {
  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('header pages use the fast fade and retain Home at $size', (
      tester,
    ) async {
      final harness = await mount(tester, size);
      final router = harness.container.read(routerProvider);
      final home = find.byType(CatalogueScreen, skipOffstage: false);
      final homeState = tester.state(home);
      final homeRect = tester.getRect(home);
      for (final destination in destinations) {
        if (destination.path == 'downloads' || destination.path == 'settings') {
          // The bar slides the viewport; a pushed route plays its own motion.
          unawaited(router.push<void>('/${destination.path}'));
        } else {
          await tapDestinationKey(tester, destination.key);
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        final page = find.byType(destination.type);
        final context = tester.element(page);
        final theme = Theme.of(context);
        final builder = theme.pageTransitionsTheme.builders[theme.platform]!;
        expect(builder, isA<InkoraPageTransitionsBuilder>());
        final route = ModalRoute.of(context)! as PageRoute;
        expect(route.transitionDuration, InkoraMotion.route);
        expect(route.reverseTransitionDuration, InkoraMotion.routeReverse);
        expect(tester.state(home), same(homeState));
        await tester.pumpAndSettle();
        expect(tester.getRect(page), homeRect);
        router.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.state(home), same(homeState));
        await tester.pumpAndSettle();
        expect(tester.getRect(home), homeRect);
        expect(router.routeInformationProvider.value.uri.path, '/');
      }
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    });

    for (final systemMotion in [false, true]) {
      testWidgets('header motion is disabled at $size (system $systemMotion)', (
        tester,
      ) async {
        if (systemMotion) {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
        }
        final harness = await mount(tester, size, reduceMotion: !systemMotion);
        final router = harness.container.read(routerProvider);
        for (final destination in destinations) {
          await tapDestinationKey(tester, destination.key);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 1));
          expect(tester.getTopLeft(find.byType(destination.type)), Offset.zero);
          router.pop();
          await tester.pumpAndSettle();
          expect(router.routeInformationProvider.value.uri.path, '/');
        }
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      });
    }
  }

  testWidgets(
    'platform predictive Back cancels or pops only the visible destination',
    (tester) async {
      final harness = await mount(tester, const Size(1280, 800));
      final router = harness.container.read(routerProvider);
      for (final destination in destinations) {
        await tapDestinationKey(tester, destination.key);
        await tester.pumpAndSettle();
        final page = find.byType(destination.type);
        final rect = tester.getRect(page);
        expect(await backEvent(tester, 'startBackGesture'), isTrue);
        await backEvent(tester, 'updateBackGestureProgress');
        await tester.pump();
        await backEvent(tester, 'cancelBackGesture');
        await tester.pumpAndSettle();
        expect(tester.getRect(page), rect);
        expect(await backEvent(tester, 'startBackGesture'), isTrue);
        await backEvent(tester, 'updateBackGestureProgress');
        await tester.pump();
        await backEvent(tester, 'commitBackGesture');
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, '/');
      }

      router.go('/settings/language');
      await tester.pumpAndSettle();
      final category = find.byWidgetPredicate(
        (widget) => widget is SettingsScreen && widget.section == 'language',
      );
      final categoryRect = tester.getRect(category);
      expect(await backEvent(tester, 'startBackGesture'), isTrue);
      await backEvent(tester, 'updateBackGestureProgress');
      await tester.pump();
      await backEvent(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(tester.getRect(category), categoryRect);
      expect(await backEvent(tester, 'startBackGesture'), isTrue);
      await backEvent(tester, 'updateBackGestureProgress');
      await tester.pump();
      await backEvent(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/');
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets('choosing a settings search result closes the search card', (
    tester,
  ) async {
    final harness = await mount(tester, const Size(1280, 800));
    await openSettings(tester);
    await tester.pumpAndSettle();
    final workspace = tester.element(find.byType(SettingsWorkspace));
    await tester.tap(find.byKey(const Key('settings-search-toggle')));
    await tester.pumpAndSettle();
    final search = find.byKey(const Key('settings-search'));
    await tester.enterText(search, 'language');
    await tester.pumpAndSettle();
    for (final id in ['language', 'gestures']) {
      await tester.enterText(search, id == 'language' ? 'language' : 'gest');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('settings-result-$id')));
      await tester.pumpAndSettle();
      // A result closes the search card: the language row is on this page, the
      // others open their own page above it.
      expect(tester.element(find.byType(SettingsWorkspace)), same(workspace));
      expect(search, findsNothing);
      if (id == 'gestures') break;
      await tester.tap(find.byKey(const Key('settings-search-toggle')));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  for (final edge in [0, 1]) {
    testWidgets(
      'reader Back excludes the covered settings navigators ($edge)',
      (tester) async {
        final harness = await mount(tester, const Size(1280, 800));
        final router = harness.container.read(routerProvider);
        router.go('/settings/language');
        await tester.pumpAndSettle();
        final workspace = find.byType(SettingsWorkspace, skipOffstage: false);
        final original = tester.getRect(workspace);
        unawaited(router.push<void>('/reader/book-a'));
        await tester.pumpAndSettle();
        final reader = find.byType(ReaderScreen);
        expect(reader, findsOneWidget);
        for (final cancel in [true, false]) {
          expect(
            await backEvent(tester, 'startBackGesture', edge: edge),
            isTrue,
          );
          await backEvent(tester, 'updateBackGestureProgress', edge: edge);
          await tester.pump();
          expect(tester.getRect(workspace), original);
          await backEvent(
            tester,
            cancel ? 'cancelBackGesture' : 'commitBackGesture',
            edge: edge,
          );
          await tester.pumpAndSettle();
        }
        expect(
          router.routeInformationProvider.value.uri.path,
          '/settings/language',
        );
        expect(reader, findsNothing);
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }
}
