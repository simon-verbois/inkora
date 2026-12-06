import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/app/widgets/ink_dropdown.dart';
import 'package:inkora/app/widgets/ink_screen_header.dart';
import 'package:inkora/app/widgets/ink_settings_section.dart';
import 'package:inkora/app/widgets/inkora_widgets.dart';
import 'package:inkora/features/connection/application/session_controller.dart';
import 'package:inkora/features/settings/data/ui_preferences_store.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/features/settings/presentation/appearance_picker.dart';
import 'package:inkora/features/settings/presentation/servers_screen.dart';
import 'package:inkora/features/settings/presentation/settings_sections.dart';
import 'package:inkora/reader/data/reader_store.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_settings_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/onboarding_visuals.dart' show chooseSetupMode;
import '../../support/polling.dart';
import '../../support/reader_preferences.dart';
import '../../support/ui_harness.dart';

void main() {
  void size(WidgetTester tester, Size value) {
    tester.view.physicalSize = value;
    tester.view.devicePixelRatio = 1;
  }

  void resetView(WidgetTester tester) {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
  }

  testWidgets(
    'tablet settings keep one header level and the bottom navigation while editors survive resize',
    (tester) async {
      size(tester, const Size(1200, 800));
      resetView(tester);
      final harness = await UiHarness.create(
        tester,
        preferences: const UiPreferences(locale: 'en'),
      );
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      final router = harness.container.read(routerProvider);
      router.go('/settings');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-sidebar')), findsOneWidget);
      expect(find.byType(ServersScreen), findsOneWidget);
      expect(find.byType(AppearancePicker), findsNothing);
      // The wide form uses an inline title; compact pages use a screen header.
      void checkShellHeader() {
        final size = tester.view.physicalSize;
        final wide = size.width >= 800;
        final rail = find.byKey(const Key('navigation-rail'));
        expect(rail, findsNothing);
        expect(find.byType(InkoraWordmark), findsNothing);
        final header = find.byType(InkScreenHeader);
        if (wide) {
          expect(header, findsNothing);
          expect(find.byKey(const Key('settings-pane-title')), findsOneWidget);
          expect(find.byType(BackButton), findsNothing);
        } else if (router.routeInformationProvider.value.uri.path !=
            '/settings') {
          expect(header, findsOneWidget);
          expect(find.byKey(const Key('settings-pane-title')), findsNothing);
          expect(
            find.descendant(of: header, matching: find.byType(BackButton)),
            findsOneWidget,
          );
        }
      }

      checkShellHeader();
      await tester.tap(find.byKey(const ValueKey('settings-category-quality')));
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        '/settings/quality',
      );
      checkShellHeader();
      expect(
        find.descendant(
          of: find.byKey(const Key('settings-pane-title')),
          matching: find.text('Image quality'),
        ),
        findsOneWidget,
      );
      final editor = tester.state<ReaderSettingsSheetState>(
        find.byType(ReaderSettingsSheet),
      );
      await chooseReaderPreference(
        tester,
        'reader-choice-quality-all-sampling-nearest',
      );
      for (final keyboardHeight in [300.0, 450.0, 500.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: keyboardHeight);
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(ReaderSettingsSheet)), same(editor));
        expect(find.text('Save'), findsNothing);
        expect(find.byKey(const Key('reader-settings-menu')), findsNothing);
      }
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      for (final viewport in [
        const Size(799, 1200),
        const Size(800, 1200),
        const Size(999, 700),
        const Size(1000, 700),
        const Size(1200, 800),
      ]) {
        size(tester, viewport);
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(ReaderSettingsSheet)), same(editor));
        checkShellHeader();
        expect(
          router.routeInformationProvider.value.uri.path,
          '/settings/quality',
        );
        expect(
          selectedReaderPreference(tester, 'quality-all-sampling'),
          'nearest',
        );
        expect(
          find.byKey(const Key('settings-sidebar')),
          viewport.width >= 800 ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
      final account = harness.container
          .read(sessionProvider)
          .session!
          .accountId;
      final saved = await tester.runAsync(
        () => ReaderStore(
          harness.database,
          account,
        ).overrides(SettingsScope.global, ''),
      );
      expect(
        saved!.imageQuality![RasterFormat.jpeg]!.sampling,
        ImageSampling.nearest,
      );
      await harness.close(tester);
    },
  );

  testWidgets(
    'all tablet settings pages share a localized pane title and content column',
    (tester) async {
      size(tester, const Size(1280, 900));
      resetView(tester);
      final harness = await UiHarness.create(
        tester,
        preferences: const UiPreferences(locale: 'fr'),
      );
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      final router = harness.container.read(routerProvider);
      Rect? reference;
      for (final path in [
        'quality',
        'servers',
        'appearance',
        'gestures',
        'reading',
        'library-defaults/library-a',
        'reading-defaults',
        'language',
        'downloads',
        'transfer',
        'accessibility',
        'about',
      ]) {
        router.go('/settings/$path');
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('settings-sidebar')), findsOneWidget);
        final frame = find.byKey(const Key('settings-page-content'));
        final column = find
            .descendant(of: frame, matching: find.byType(ConstrainedBox))
            .first;
        final rect = tester.getRect(column);
        final detail =
            path.startsWith('library-defaults/') || path == 'reading-defaults';
        final title = find.byKey(const Key('settings-pane-title'));
        expect(title, detail ? findsNothing : findsOneWidget, reason: path);
        if (!detail) {
          final label = find.descendant(
            of: title,
            matching: find.text(
              AppStrings('fr').text(settingsSectionTitle(path)),
            ),
          );
          expect(label, findsOneWidget, reason: path);
          expect(tester.widget<Semantics>(title).properties.header, isTrue);
          expect(
            DefaultTextStyle.of(tester.element(label)).style.color,
            InkSettingsHeading.titleStyleOf(tester.element(label))?.color,
          );
          expect(
            tester.getTopLeft(title).dx,
            rect.left + InkoraLayout.settingsPageInset,
          );
          expect(
            tester.getTopLeft(title).dy,
            rect.top + InkoraLayout.settingsPageInset,
          );
        }
        expect(
          rect.top,
          // Detail pages scroll behind the faded header, so the column starts
          // at the same place as the pane-title pages.
          InkSpace.md,
          reason: path,
        );
        reference ??= rect;
        expect(rect.left, reference.left, reason: path);
        expect(rect.width, reference.width, reason: path);
        expect(rect.width, InkoraLayout.maxSettingsWidth);
        expect(tester.takeException(), isNull);
      }
      router.go('/settings/reading');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manga shelf'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-sidebar')), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        '/settings/reading',
      );
      await harness.close(tester);
    },
  );

  testWidgets(
    'the sidebar fades at the safe bottom and its last item clears it',
    (tester) async {
      size(tester, const Size(1200, 510));
      resetView(tester);
      tester.view.padding = const FakeViewPadding(bottom: 16);
      addTearDown(tester.view.resetPadding);
      final harness = await UiHarness.create(tester);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      harness.container.read(routerProvider).go('/settings/quality');
      await tester.pumpAndSettle();
      final sidebar = find.byKey(
        const PageStorageKey('settings-sidebar-scroll'),
      );
      final fade = find.byKey(const Key('settings-sidebar-bottom-fade'));
      expect(tester.getRect(fade).bottom, 494);
      expect(tester.getRect(sidebar).bottom, tester.getRect(fade).bottom);
      final scroll = find
          .descendant(of: sidebar, matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scroll).position;
      // The lazy list refines its extent as the last items build.
      for (var i = 0; i < 3; i++) {
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      final last = find.byKey(const ValueKey('settings-category-about'));
      final label = find.descendant(
        of: last,
        matching: find.text('About Inkora'),
      );
      expect(tester.getRect(label).bottom, lessThan(tester.getRect(fade).top));
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(
        harness.container
            .read(routerProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '/settings/about',
      );
      await harness.close(tester);
    },
  );

  testWidgets(
    'setup keeps its library draft and footer when rotating and resizing',
    (tester) async {
      size(tester, const Size(1200, 800));
      resetView(tester);
      final harness = await UiHarness.create(
        tester,
        preferences: const UiPreferences(locale: 'en', setupStep: 3),
      );
      addTearDown(() => harness.close(tester));
      await tester.runAsync(
        () =>
            UiPreferencesStore(harness.database)
                .update((p) => p.copyWith(setupCompleted: false)),
      );
      await harness.mount(tester);
      expect(find.byKey(const Key('setup-sidebar')), findsOneWidget);
      await tester.tap(find.text('Manga shelf'));
      await tester.pumpAndSettle();
      final editor = tester.state<ReaderSettingsSheetState>(
        find.byType(ReaderSettingsSheet),
      );
      final mode = find.byKey(const Key('reader-mode-selector'));
      await chooseSetupMode(tester, 'webtoon');
      await settleAsync(tester, delay: const Duration(milliseconds: 50));
      for (final viewport in [
        const Size(800, 1200),
        const Size(650, 700),
        const Size(1200, 800),
      ]) {
        size(tester, viewport);
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(ReaderSettingsSheet)), same(editor));
        expect(
          tester.widget<InkDropdown<ReadingMode>>(mode).value,
          ReadingMode.webtoon,
        );
        expect(find.byKey(const Key('setup-back')), findsNothing);
        expect(
          find.byKey(const Key('setup-library-back')).hitTestable(),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.byKey(const Key('setup-library-back')));
      await tester.pumpAndSettle();
      expect(find.byType(ReaderSettingsSheet), findsNothing);
      final account = harness.container
          .read(sessionProvider)
          .session!
          .accountId;
      final saved = await tester.runAsync(
        () => ReaderStore(
          harness.database,
          account,
        ).overrides(SettingsScope.library, 'library-a'),
      );
      expect(saved!.mode, ReadingMode.webtoon);
      await harness.close(tester);
    },
  );

  for (final language in languageNames.keys) {
    testWidgets(
      '$language landscape categories, appearance groups and setup fit at normal and large text',
      (tester) async {
        size(tester, const Size(1200, 800));
        resetView(tester);
        final harness = await UiHarness.create(
          tester,
          preferences: UiPreferences(locale: language),
        );
        addTearDown(() => harness.close(tester));
        await harness.mount(tester);
        final router = harness.container.read(routerProvider);
        router.go('/settings/appearance');
        await tester.pumpAndSettle();
        final light = find.byKey(const Key('light-theme-group'));
        final dark = find.byKey(const Key('dark-theme-group'));
        final coverCounts = find.byKey(const Key('home-portrait-columns'));
        // The rail fits its longest localized word (the square test font
        // widens it), so pair the groups whenever the pane keeps 720px.
        final pane = tester.getTopRight(dark).dx - tester.getTopLeft(light).dx;
        if (pane >= 720) {
          expect(
            tester.getTopLeft(dark).dx,
            greaterThan(tester.getTopRight(light).dx),
          );
        } else {
          expect(
            tester.getTopLeft(dark).dy,
            greaterThan(tester.getBottomLeft(light).dy),
          );
        }
        await tester.ensureVisible(coverCounts);
        await tester.pumpAndSettle();
        expect(coverCounts.hitTestable(), findsOneWidget);
        expect(find.byKey(const Key('navigation-rail')), findsNothing);
        expect(tester.takeException(), isNull);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        await tester.pumpAndSettle();
        size(tester, const Size(320, 640));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('theme-midnight')),
          -250,
        );
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(dark).dy,
          greaterThan(tester.getBottomLeft(light).dy),
        );
        expect(tester.takeException(), isNull);
        size(tester, const Size(1200, 800));
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => UiPreferencesStore(harness.database)
              .update((p) => p.copyWith(setupStep: 1, setupCompleted: false)),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('setup-sidebar')), findsOneWidget);
        expect(
          find.byKey(const Key('setup-next')).hitTestable(),
          findsOneWidget,
        );
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('setup-sidebar')), findsNothing);
        expect(
          find.byKey(const Key('setup-next')).hitTestable(),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }
}
