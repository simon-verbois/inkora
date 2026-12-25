import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/widgets/ink_dropdown.dart';
import 'package:inkora/features/settings/application/ui_preferences_provider.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/reader/domain/gesture_zones.dart';

import '../../support/polling.dart';
import '../../support/ui_harness.dart';

void main() {
  UiPreferences preferences(UiHarness harness) =>
      harness.container.read(uiPreferencesProvider).requireValue;

  testWidgets('language choices persist a locale or follow the system', (
    tester,
  ) async {
    final harness = await UiHarness.create(tester);
    addTearDown(() => harness.close(tester));
    await harness.mount(tester);
    harness.container.read(routerProvider).go('/settings/language');
    await tester.pumpAndSettle();
    InkChoiceTile<String> picker() => tester.widget<InkChoiceTile<String>>(
      find.byType(InkChoiceTile<String>),
    );
    expect(picker().value, 'en');
    expect(picker().items.first.value, 'system');

    picker().onChanged!('system');
    await pumpUntil(tester, () => preferences(harness).locale == null);
    await tester.pumpAndSettle();
    expect(picker().value, 'system');

    picker().onChanged!('fr');
    await pumpUntil(tester, () => preferences(harness).locale == 'fr');
    await tester.pumpAndSettle();
    expect(picker().value, 'fr');
    await harness.close(tester);
  });

  testWidgets('an unsupported stored locale shows the system choice', (
    tester,
  ) async {
    final harness = await UiHarness.create(
      tester,
      preferences: const UiPreferences(locale: 'xx'),
    );
    addTearDown(() => harness.close(tester));
    await harness.mount(tester);
    harness.container.read(routerProvider).go('/settings/language');
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<InkChoiceTile<String>>(find.byType(InkChoiceTile<String>))
          .value,
      'system',
    );
    await harness.close(tester);
  });

  testWidgets('gesture presets save their zones and skip unchanged choices', (
    tester,
  ) async {
    final harness = await UiHarness.create(tester);
    addTearDown(() => harness.close(tester));
    await harness.mount(tester);
    harness.container.read(routerProvider).go('/settings/gestures');
    await tester.pumpAndSettle();
    InkDropdown<GesturePreset> picker() =>
        tester.widget<InkDropdown<GesturePreset>>(
          find.byType(InkDropdown<GesturePreset>),
        );
    final initial = preferences(harness).gestures;
    var changes = 0;
    final listener = harness.container.listen(
      uiPreferencesProvider,
      (_, _) => changes++,
    );
    addTearDown(listener.close);

    picker().onChanged!(initial.preset);
    await settleAsync(tester, turns: 2);
    expect(changes, 0, reason: 'choosing the current preset writes nothing');

    picker().onChanged!(GesturePreset.fullPage);
    await pumpUntil(
      tester,
      () => preferences(harness).gestures.preset == GesturePreset.fullPage,
    );
    await tester.pumpAndSettle();
    final saved = preferences(harness).gestures;
    final expected = GestureZones.forPreset(GesturePreset.fullPage);
    expect(
      (saved.left, saved.right, saved.top, saved.bottom, saved.showSystemBars),
      (
        expected.left,
        expected.right,
        expected.top,
        expected.bottom,
        expected.showSystemBars,
      ),
    );
    expect(picker().value, GesturePreset.fullPage);
    await harness.close(tester);
  });
}
