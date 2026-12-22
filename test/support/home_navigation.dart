import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inkora/app/theme/inkora_motion.dart';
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
  // Settings shows no bar: from inside it, the index is already open.
  if (find.byKey(const Key('home-menu')).evaluate().isNotEmpty) {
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
  final menuDestination = switch (key) {
    'open-settings' || 'settings' => 'settings',
    'reading-history-action' || 'history' => 'history',
    _ => null,
  };
  if (menuDestination != null) {
    await tester.tap(find.byKey(const Key('home-menu')));
    await tester.pumpAndSettle();
    final row = find.byKey(ValueKey('home-menu-$menuDestination'));
    final scroll = find.descendant(
      of: find.byKey(const Key('home-navigation-drawer')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(row, 120, scrollable: scroll);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pump();
    final drawer = find.byKey(const Key('home-navigation-drawer'));
    for (var frame = 0; drawer.evaluate().isNotEmpty && frame < 5; frame++) {
      await tester.pump(InkoraMotion.fast);
    }
    await tester.pump();
  } else {
    await tester.tap(find.byKey(ValueKey(key)));
  }
}
