import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Whether a Filters-panel choice is on: a status segment (accent fill) or a
/// toggle row (its switch).
bool choiceSelected(WidgetTester tester, Finder choice) {
  final toggle = find.descendant(of: choice, matching: find.byType(Switch));
  if (toggle.evaluate().isNotEmpty) return tester.widget<Switch>(toggle).value;
  return tester.widget<Material>(choice).color ==
      Theme.of(tester.element(choice)).colorScheme.primary;
}
