import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Taps a volume option (`volume-view`, `volume-order`, `volume-select`) of the
/// floating Options menu, opening it first. In selection mode `volume-select`
/// is the exit button and is tapped directly.
Future<void> tapVolumeOption(WidgetTester tester, String key) async {
  final options = find.byKey(const Key('volume-options'));
  if (options.evaluate().isNotEmpty) {
    await tester.tap(options);
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

/// Chooses a volume reading-state filter (`all`, `unread`, `inProgress`,
/// `downloaded`) from the floating Filters menu.
Future<void> chooseVolumeFilter(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(const Key('volume-quick-filters')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('volume-filter-$name')));
  await tester.pumpAndSettle();
}
