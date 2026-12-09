import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/widgets/ink_dropdown.dart';
import 'package:inkora/reader/domain/gesture_zones.dart';
import 'package:inkora/reader/presentation/reader_settings_layout.dart';
import 'package:material_ui/material_ui.dart';

import 'onboarding_visuals.dart' show chooseSetupMode;

/// Choose through the actual dropdown route, including offscreen options.
Future<void> chooseReaderPreference(WidgetTester tester, String key) async {
  if (!key.startsWith('reader-choice-')) {
    final target = find.byKey(Key(key));
    await Scrollable.ensureVisible(tester.element(target), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
    return;
  }
  if (key.startsWith('reader-choice-mode-')) {
    await chooseSetupMode(tester, key.substring('reader-choice-mode-'.length));
    return;
  }
  if (key.startsWith('reader-choice-scope-')) {
    await tester.tap(find.byKey(const Key('reader-settings-scope')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
  } else {
    final selector = find.byWidgetPredicate(
      (widget) =>
          widget is InkDropdown<String> &&
          widget.items.any((item) => item.key == Key(key)),
    );
    // Settings forms scroll beneath the floating header: centre the field.
    await Scrollable.ensureVisible(tester.element(selector), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(selector);
    await tester.pumpAndSettle();
    final target = find.byKey(Key(key));
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
  }
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 30)),
  );
  await tester.pumpAndSettle();
}

Future<void> chooseGesturePreset(WidgetTester tester, String preset) async {
  final selector = find.byType(InkDropdown<GesturePreset>);
  await Scrollable.ensureVisible(tester.element(selector), alignment: .5);
  await tester.pumpAndSettle();
  await tester.tap(selector);
  await tester.pumpAndSettle();
  final target = find.byKey(ValueKey('gesture-preset-$preset'));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

String selectedReaderPreference(WidgetTester tester, String id) => tester
    .widget<ReaderChoiceGroup>(
      find.byWidgetPredicate((w) => w is ReaderChoiceGroup && w.id == id),
    )
    .selected;
