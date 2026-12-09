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
    // Settings no longer lists About: guided setup is offered from the About
    // page, opened from the profile menu.
    expect(find.text('Guided setup'), findsNothing);
    expect(find.text('About Inkora'), findsNothing);
    router.go('/');
    await tester.pumpAndSettle();
    await openAboutFromProfile(tester);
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
      harness.container.read(routerProvider).go('/settings/quality');
      await tester.pumpAndSettle();
      final toggle = find.byKey(const Key('settings-sidebar-search-toggle'));
      final field = find.byKey(const Key('settings-sidebar-search'));
      final heading = find.byKey(const Key('settings-sidebar-heading'));
      final strings = AppStrings(locale.languageCode);
      expect(
        find.descendant(
          of: find.byKey(const Key('settings-pane-title')),
          matching: find.text(strings.text('Image quality')),
        ),
        findsOneWidget,
      );
      expect(field, findsNothing);
      expect(find.byTooltip(strings.text('Search settings')), findsOneWidget);
      expect(
        tester.getCenter(toggle).dx,
        greaterThan(tester.getCenter(heading).dx),
      );
      expect(
        (tester.getCenter(toggle).dy - tester.getCenter(heading).dy).abs(),
        lessThan(1),
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(tester.getRect(field).overlaps(tester.getRect(heading)), isTrue);
      await tester.enterText(field, strings.text('Language'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('settings-category-language')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings-category-downloads')),
        findsNothing,
      );
      expect(
        harness.container
            .read(routerProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '/settings/quality',
      );
      await tester.tap(find.byKey(const Key('close-search')));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      // The bottom overlay reduces the available category height; long
      // localized rows may be lazily built below the first viewport.
      final categories = find
          .descendant(
            of: find.byKey(const Key('settings-sidebar')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-category-appearance')),
        100,
        scrollable: categories,
      );
      expect(
        find.byKey(const ValueKey('settings-category-appearance')),
        findsOneWidget,
      );
      tester.state<ScrollableState>(categories).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    });
  }
  for (final reducedMotion in [false, true]) {
    testWidgets(
      'search overlay covers the heading with reduced motion $reducedMotion',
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
        harness.container.read(routerProvider).go('/settings/quality');
        await tester.pumpAndSettle();
        final toggle = find.byKey(const Key('settings-sidebar-search-toggle'));
        final heading = find.byKey(const Key('settings-sidebar-heading'));
        final field = find.byKey(const Key('settings-sidebar-search'));
        final closedRect = tester.getRect(heading);
        final categoryTop = tester.getTopLeft(
          find.byKey(const ValueKey('settings-category-servers')),
        );
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isTrue);
        // The overlay floats over the heading: nothing beneath moves.
        expect(tester.getRect(heading), closedRect);
        expect(
          tester.getTopLeft(
            find.byKey(const ValueKey('settings-category-servers')),
          ),
          categoryTop,
        );
        expect(tester.getRect(field).overlaps(closedRect), isTrue);
        expect(
          tester.getRect(find.byKey(const Key('search-overlay'))).left,
          lessThan(closedRect.right),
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
        expect(tester.getRect(heading), closedRect);
        expect(field, findsNothing);
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }
  for (final height in [600.0, 753.0]) {
    testWidgets(
      'sidebar scrolls without a scrollbar and reaches final category at $height',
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
        router.go('/settings/appearance');
        await tester.pumpAndSettle();
        final menu = find.byKey(const Key('settings-sidebar'));
        expect(find.byKey(const Key('settings-sidebar-search')), findsNothing);
        expect(
          find.byKey(const Key('settings-sidebar-divider')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: menu, matching: find.byType(Scrollbar)),
          findsNothing,
        );
        final scrollable = find
            .descendant(of: menu, matching: find.byType(Scrollable))
            .first;
        expect(
          tester.state<ScrollableState>(scrollable).position.maxScrollExtent,
          greaterThan(0),
        );
        expect(find.byKey(const Key('settings-sidebar-setup')), findsNothing);
        final last = find.byKey(
          const ValueKey('settings-category-diagnostics'),
        );
        await tester.scrollUntilVisible(last, 120, scrollable: scrollable);
        await tester.pumpAndSettle();
        expect(last.hitTestable(), findsOneWidget);
        expect(
          find.byKey(const ValueKey('settings-category-about')),
          findsNothing,
        );
        await tester.tap(last);
        await tester.pumpAndSettle();
        expect(
          router.routeInformationProvider.value.uri.path,
          '/settings/diagnostics',
        );
        router.go('/');
        await tester.pumpAndSettle();
        await openAboutFromProfile(tester);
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
