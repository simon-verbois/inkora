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

Future<void> tapHomeAction(WidgetTester tester, String destination) async {
  if (destination == 'settings' || destination == 'history') {
    await tapDestinationKey(tester, destination);
  } else {
    await tester.tap(find.byKey(ValueKey('open-$destination')));
  }
  await tester.pumpAndSettle();
}

/// Open the library drawer from the bottom navigation.
Future<void> openLibraryChoice(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('open-libraries')));
  await tester.pumpAndSettle();
}

Future<void> openSettings(WidgetTester tester, {bool settle = true}) async {
  await tapDestinationKey(tester, 'settings');
  if (settle) await tester.pumpAndSettle();
}

/// About is the last row of the Settings index, or of the wide sidebar.
Future<void> openAbout(WidgetTester tester) async {
  // The bar shows on every Settings page: open the index from anywhere.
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
  final barKey = switch (key) {
    'settings' => 'open-settings',
    'history' => 'reading-history-action',
    _ => key,
  };
  await tester.tap(find.byKey(ValueKey(barKey)));
}
