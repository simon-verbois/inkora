import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/features/settings/presentation/setup_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/home_navigation.dart';
import '../../support/ui_harness.dart';

void main() {
  testWidgets('compact settings opens guided setup only from About', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await UiHarness.create(tester);
    addTearDown(() => harness.close(tester));
    await harness.mount(tester);
    final router = harness.container.read(routerProvider);
    router.go('/settings');
    await tester.pumpAndSettle();
    // The index does not list guided setup: it is offered from the About page,
    // the last row of the index.
    expect(find.text('Guided setup'), findsNothing);
    await openAbout(tester);
    final setup = find.byKey(const Key('about-guided-setup'));
    await tester.ensureVisible(setup);
    await tester.pumpAndSettle();
    await tester.tap(setup);
    await tester.pumpAndSettle();
    expect(find.byType(SetupScreen), findsOneWidget);
    expect(
      tester.widget<SetupScreen>(find.byType(SetupScreen)).editing,
      isTrue,
    );
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });
  for (final locale in AppStrings.supportedLocales) {
    testWidgets('tablet search is revealed on demand and clears in $locale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1205, 753);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final harness = await UiHarness.create(
        tester,
        preferences: UiPreferences(locale: locale.languageCode),
      );
      addTearDown(() => harness.close(tester));
      await harness.mount(tester, textScale: 1.3);
      harness.container.read(routerProvider).go('/settings');
      await tester.pumpAndSettle();
      final toggle = find.byKey(const Key('settings-search-toggle'));
      final field = find.byKey(const Key('settings-search'));
      final strings = AppStrings(locale.languageCode);
      expect(field, findsNothing);
      expect(find.byTooltip(strings.text('Search settings')), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      // The bar floats centred at the top over the page.
      expect(
        tester.getRect(find.byKey(const Key('search-overlay'))).top,
        lessThan(40),
      );
      await tester.enterText(field, strings.text('Language'));
      await tester.pumpAndSettle();
      final results = find.byKey(const Key('search-results'));
      expect(
        find.descendant(
          of: results,
          matching: find.text(strings.text('Language')),
        ),
        findsOneWidget,
      );
      expect(
        harness.container
            .read(routerProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '/settings',
      );
      await tester.tap(find.byKey(const Key('close-search')));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    });
  }
  for (final reducedMotion in [false, true]) {
    testWidgets(
      'search overlay floats at the top with reduced motion $reducedMotion',
      (tester) async {
        tester.view.physicalSize = const Size(1205, 753);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        final harness = await UiHarness.create(
          tester,
          preferences: UiPreferences(reduceMotion: reducedMotion),
        );
        addTearDown(() => harness.close(tester));
        await harness.mount(tester);
        harness.container.read(routerProvider).go('/settings');
        await tester.pumpAndSettle();
        final toggle = find.byKey(const Key('settings-search-toggle'));
        final header = find.byKey(const Key('settings-header'));
        final field = find.byKey(const Key('settings-search'));
        final closedRect = tester.getRect(header);
        final rowTop = tester.getTopLeft(
          find.byKey(const ValueKey('settings-entry-servers')),
        );
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isTrue);
        // The card floats above the page: nothing beneath moves.
        expect(tester.getRect(header), closedRect);
        expect(
          tester.getTopLeft(
            find.byKey(const ValueKey('settings-entry-servers')),
          ),
          rowTop,
        );
        expect(
          tester.getRect(find.byKey(const Key('search-overlay'))).top,
          lessThan(40),
        );
        final editable = find.descendant(
          of: field,
          matching: find.byType(EditableText),
        );
        final editableState = tester.state<EditableTextState>(editable);
        tester.view.viewInsets = const FakeViewPadding(bottom: 503);
        await tester.pumpAndSettle();
        expect(tester.state<EditableTextState>(editable), same(editableState));
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(tester.state<EditableTextState>(editable), same(editableState));
        await tester.tap(find.byKey(const Key('close-search')));
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isFalse);
        expect(tester.getRect(header), closedRect);
        expect(field, findsNothing);
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }
  for (final height in [600.0, 753.0]) {
    testWidgets(
      'the settings page scrolls to its last rows and About opens guided setup at $height',
      (tester) async {
        tester.view.physicalSize = Size(1205, height);
        tester.view.devicePixelRatio = 1;
        tester.view.viewPadding = const FakeViewPadding(top: 64, bottom: 40);
        tester.view.padding = const FakeViewPadding(top: 64, bottom: 40);
        addTearDown(tester.view.resetViewPadding);
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        final harness = await UiHarness.create(
          tester,
          preferences: const UiPreferences(locale: 'fr'),
        );
        addTearDown(() => harness.close(tester));
        await harness.mount(tester);
        final router = harness.container.read(routerProvider);
        router.go('/settings');
        await tester.pumpAndSettle();
        final scrollable = find
            .descendant(
              of: find.byKey(const Key('settings-index-scroll')),
              matching: find.byType(Scrollable),
            )
            .first;
        expect(
          tester.state<ScrollableState>(scrollable).position.maxScrollExtent,
          greaterThan(0),
        );
        final last = find.byKey(const ValueKey('settings-entry-diagnostics'));
        await tester.scrollUntilVisible(last, 120, scrollable: scrollable);
        await tester.pumpAndSettle();
        expect(last.hitTestable(), findsOneWidget);
        await tester.tap(last);
        await tester.pumpAndSettle();
        expect(
          router.routerDelegate.currentConfiguration.last.matchedLocation,
          '/settings/diagnostics',
        );
        await openAbout(tester);
        final setup = find.byKey(const Key('about-guided-setup'));
        await tester.ensureVisible(setup);
        await tester.pumpAndSettle();
        expect(setup.hitTestable(), findsOneWidget);
        await tester.tap(setup);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('setup-sidebar')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }
}
