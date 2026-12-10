import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/settings/presentation/settings_sections.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/ui_harness.dart';

void main() {
  test('four groups, distinct icons and a path for every section', () {
    expect(SettingsGroup.values.map((g) => g.label), [
      'Account',
      'Reading',
      'Appearance and language',
      'Storage and data',
    ]);
    expect(
      settingsSections.map((s) => s.icon).toSet(),
      hasLength(settingsSections.length),
      reason: 'one distinct icon per section',
    );
    expect(settingsSections.map((s) => s.id).toSet(), {
      'servers',
      'reading',
      'reader',
      'gestures',
      'quality',
      'appearance',
      'library-display',
      'language',
      'accessibility',
      'downloads',
      'transfer',
      'diagnostics',
    });
    // Sections are listed in group order.
    final order = settingsSections.map((s) => s.group.index).toList();
    expect(order, [...order]..sort());
    final strings = AppStrings('en');
    expect(
      settingsSectionPath(
        strings,
        settingsSections.firstWhere((s) => s.id == 'gestures'),
      ),
      'Reading › Gestures',
    );
    expect(searchSettings(strings, 'gest').map((s) => s.id), ['gestures']);
    // A group name finds its sections.
    expect(searchSettings(strings, 'storage and').map((s) => s.id), [
      'downloads',
      'transfer',
      'diagnostics',
    ]);
    expect(searchSettings(strings, ''), hasLength(settingsSections.length));
    // Keywords find a page by a word that is only inside it.
    for (final (query, id) in [
      ('wi-fi', 'downloads'),
      ('deepen blacks', 'quality'),
      ('reduce motion', 'accessibility'),
      ('genres', 'library-display'),
      ('penciller', 'library-display'),
      ('sepia', 'appearance'),
      ('theme', 'appearance'),
      ('font', 'accessibility'),
      ('orientation', 'reader'),
      ('quota', 'downloads'),
      ('cache', 'downloads'),
      ('sort', 'downloads'),
    ]) {
      expect(
        searchSettings(strings, query).map((s) => s.id),
        contains(id),
        reason: query,
      );
    }
    // English keywords stay searchable in another language.
    expect(
      searchSettings(AppStrings('fr'), 'wi-fi').map((s) => s.id),
      contains('downloads'),
    );
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'phone settings index groups sections and searches with paths at $scale',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final harness = await UiHarness.create(tester);
        addTearDown(() => harness.close(tester));
        await harness.mount(tester, textScale: scale);
        final router = harness.container.read(routerProvider);
        router.go('/settings');
        await tester.pumpAndSettle();
        final list = find.byWidget(
          tester.widget<Scrollable>(
            find
                .descendant(
                  of: find.byKey(const Key('settings-index-scroll')),
                  matching: find.byType(Scrollable),
                )
                .first,
          ),
        );
        for (final group in SettingsGroup.values) {
          await tester.scrollUntilVisible(
            find.byKey(ValueKey('settings-group-${group.name}')),
            150,
            scrollable: list,
          );
          expect(
            find.byKey(ValueKey('settings-group-${group.name}')),
            findsOneWidget,
          );
        }
        // Search is one bottom-bar button, always reachable; its overlay is the
        // only search field, with the shared hint.
        expect(find.byType(TextField), findsNothing);
        await tester.tap(find.byKey(const Key('settings-search-toggle')));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);
        expect(find.text('Search settings'), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'gestures');
        await tester.pumpAndSettle();
        // Matches are listed in the search card, with their section path.
        expect(
          find.descendant(
            of: find.byKey(const Key('search-results')),
            matching: find.text('Reading › Gestures'),
          ),
          findsOneWidget,
        );
        // Current values belong inside their editor.
        expect(find.text('Balanced'), findsNothing);
        expect(
          find.byKey(const ValueKey('settings-group-account')),
          findsNothing,
        );
        await tester.enterText(find.byType(TextField), 'zzzz');
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('search-overlay')),
            matching: find.byKey(const Key('settings-no-results')),
          ),
          findsOneWidget,
        );
        await tester.enterText(find.byType(TextField), 'gestures');
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('search-results')),
            matching: find.text('Reading › Gestures'),
          ),
        );
        await tester.pumpAndSettle();
        // The page title equals the menu label and is not repeated in-page.
        expect(
          find.descendant(
            of: find.byKey(const Key('settings-pane-title')),
            matching: find.text('Gestures'),
          ),
          findsOneWidget,
        );
        expect(find.text('Gestures'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }

  testWidgets('wide settings sidebar uses the same groups and search paths', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await UiHarness.create(tester);
    addTearDown(() => harness.close(tester));
    await harness.mount(tester);
    harness.container.read(routerProvider).go('/settings/downloads');
    await tester.pumpAndSettle();
    final sidebar = find.byKey(const Key('settings-sidebar'));
    expect(sidebar, findsOneWidget);
    for (final group in SettingsGroup.values) {
      final heading = find.descendant(
        of: sidebar,
        matching: find.byKey(ValueKey('settings-group-${group.name}')),
      );
      // The sidebar is a lazy list: later groups are built once scrolled to.
      await tester.scrollUntilVisible(
        heading,
        120,
        scrollable: find
            .descendant(of: sidebar, matching: find.byType(Scrollable))
            .first,
      );
      expect(heading, findsOneWidget);
    }
    final sidebarScroll = tester.state<ScrollableState>(
      find.descendant(of: sidebar, matching: find.byType(Scrollable)).first,
    );
    sidebarScroll.position.jumpTo(0);
    await tester.pumpAndSettle();
    // The downloads page shows no second "Download settings" title.
    expect(find.text('Download settings'), findsNothing);
    await tester.tap(find.byKey(const Key('settings-search-toggle')));
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('settings-sidebar-search'));
    expect(
      find.descendant(of: field, matching: find.text('Search settings')),
      findsOneWidget,
    );
    await tester.enterText(field, 'image');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('search-results')),
        matching: find.text('Reading › Image quality'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });
}
