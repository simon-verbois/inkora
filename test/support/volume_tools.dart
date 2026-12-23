import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Taps a volume option (`volume-view`, `volume-order`, `volume-select`) of the
/// toolbar Options menu, opening it first. In selection mode `volume-select`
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
