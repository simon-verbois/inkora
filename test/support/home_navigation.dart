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
  if (destination == 'settings') return openSettingsFromProfile(tester);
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

/// Settings and About are reached from the profile menu, not the bottom bar.
///
/// With [settle] false the route transition is left running, for motion tests.
Future<void> openSettingsFromProfile(
  WidgetTester tester, {
  bool settle = true,
}) async {
  await tester.tap(find.byKey(const Key('profile-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('profile-settings')));
  if (settle) await tester.pumpAndSettle();
}

Future<void> openAboutFromProfile(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('profile-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('profile-about')));
  await tester.pumpAndSettle();
}

/// Tap a primary destination by its former header key. `open-settings` now
/// lives in the profile menu, the others in the bottom bar.
Future<void> tapDestinationKey(WidgetTester tester, String key) async {
  if (key == 'open-settings') return openSettingsFromProfile(tester);
  await tester.tap(find.byKey(ValueKey(key)));
}
