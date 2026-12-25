import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/polling.dart';
import '../../support/reader_preferences.dart';
import '../../support/ui_harness.dart';

void main() {
  for (final language in languageNames.keys) {
    for (final (size, scale) in [
      (const Size(320, 640), 2.0),
      (const Size(1024, 768), 1.0),
    ]) {
      testWidgets('$language quality choices fit $size/$scale', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final harness = await UiHarness.create(
          tester,
          preferences: UiPreferences(locale: language),
        );
        addTearDown(() => harness.close(tester));
        await harness.mount(tester);
        harness.container.read(routerProvider).go('/settings/quality');
        await tester.pumpAndSettle();

        await chooseReaderPreference(
          tester,
          'reader-choice-quality-all-sampling-nearest',
        );
        await settleAsync(tester, delay: const Duration(milliseconds: 50));
        expect(
          selectedReaderPreference(tester, 'quality-all-sampling'),
          'nearest',
        );
        expect(find.text(AppStrings(language).text('Save')), findsNothing);
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      });
    }
  }
  testWidgets(
    'reading groups global and library editors and retires sync navigation',
    (tester) async {
      final harness = await UiHarness.create(tester);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      final router = harness.container.read(routerProvider);
      router.go('/settings');
      await tester.pumpAndSettle();
      expect(find.text('Synchronization'), findsNothing);
      expect(find.text('Library defaults'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Image quality'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Image quality'), findsOneWidget);
      unawaited(router.push<void>('/settings/reading'));
      await tester.pumpAndSettle();
      expect(find.text('Default for all libraries'), findsOneWidget);
      expect(find.text('Uses app defaults'), findsWidgets);
      expect(find.text('Manga shelf'), findsOneWidget);
      // The first row opens the global defaults.
      await tester.tap(find.byKey(const Key('library-defaults-global')));
      await tester.pumpAndSettle();
      expect(find.text('Global defaults'), findsWidgets);
      expect(find.text('Mode'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Manga shelf'), findsOneWidget);
      await tester.tap(find.text('Manga shelf'));
      await tester.pumpAndSettle();
      // A library picks its mode through its profile.
      expect(find.byKey(const Key('library-profile')), findsOneWidget);
      expect(find.text('Mode'), findsNothing);
      expect(find.text('Webtoon image quality'), findsNothing);
      expect(find.text('Image scaling'), findsNothing);
      // Legacy synchronization entry points go back to settings.
      router.go('/settings/sync');
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/settings');
      await harness.close(tester);
    },
  );
}
