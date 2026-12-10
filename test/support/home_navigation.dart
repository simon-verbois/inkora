import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Return to the retained Home before opening one of its header destinations.
Future<void> openHomeDestination(
  WidgetTester tester,
  String destination,
) async {
  final router = GoRouter.of(
    tester.element(find.byKey(const ValueKey('shell-pages'))),
  );
  router.go('/');
  await tester.pumpAndSettle();
  if (destination == 'libraries') return;
  await tapHomeAction(tester, destination);
}

/// Use the overflow menu when the current header cannot fit direct actions.
Future<void> tapHomeAction(WidgetTester tester, String destination) async {
  if (destination == 'settings') return openSettings(tester);
  final menu = find.byKey(const Key('home-menu'));
  if (menu.evaluate().isNotEmpty) {
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('home-menu-$destination')));
  } else {
    await tester.tap(
      find.byKey(
        ValueKey(
          destination == 'history'
              ? 'reading-history-action'
              : 'open-$destination',
        ),
      ),
    );
  }
  await tester.pumpAndSettle();
}

/// Open the library choice from the Filters sheet, where the bottom-bar
/// layout offers it (the Home header no longer has a library button).
Future<void> openLibraryChoice(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('catalogue-floating-filters')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('filters-library')));
  await tester.pumpAndSettle();
}

/// Settings is the fourth destination of the bottom bar.
///
/// With [settle] false the route transition is left running, for motion tests.
Future<void> openSettings(WidgetTester tester, {bool settle = true}) async {
  await tester.tap(find.byKey(const Key('open-settings')));
  if (settle) await tester.pumpAndSettle();
}

/// About is the last row of the Settings index, or of the wide sidebar.
Future<void> openAbout(WidgetTester tester) async {
  // Settings shows no bar: from inside it, the index is already open.
  if (find.byKey(const Key('open-settings')).evaluate().isNotEmpty) {
    await openSettings(tester);
  }
  final tile = find.byKey(const Key('settings-category-about'));
  if (tile.evaluate().isNotEmpty) {
    await tester.ensureVisible(tile);
    await tester.tap(tile);
  } else {
    final row = find.byKey(const Key('settings-entry-about'));
    final scrollable = find.descendant(
      of: find.byKey(const Key('settings-index-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(row, 300, scrollable: scrollable);
    // Bring it clear of the bottom bar before tapping.
    await tester.drag(scrollable, const Offset(0, -2000));
    await tester.pumpAndSettle();
    await tester.tap(row);
  }
  await tester.pumpAndSettle();
}

/// Tap a primary destination by its key in the bottom bar.
Future<void> tapDestinationKey(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(ValueKey(key)));
}
