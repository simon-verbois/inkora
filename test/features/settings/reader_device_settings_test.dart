import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/widgets/ink_dropdown.dart';
import 'package:inkora/features/settings/application/ui_preferences_provider.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/reader/domain/reader_device_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/polling.dart';
import '../../support/ui_harness.dart';

void main() {
  UiPreferences preferences(UiHarness harness) =>
      harness.container.read(uiPreferencesProvider).requireValue;

  Future<UiHarness> open(
    WidgetTester tester,
    String page, {
    UiPreferences initial = const UiPreferences(
      setupCompleted: true,
      locale: 'en',
    ),
  }) async {
    tester.view
      ..physicalSize = const Size(600, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await UiHarness.create(tester, preferences: initial);
    addTearDown(() => harness.close(tester));
    await harness.mount(tester);
    harness.container.read(routerProvider).go('/settings/$page');
    await tester.pumpAndSettle();
    return harness;
  }

  testWidgets('the Reader page shows today\'s defaults', (tester) async {
    final harness = await open(tester, 'reader');
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const Key('reader-keep-screen-on')),
          )
          .value,
      isTrue,
    );
    expect(
      tester
          .widget<InkChoiceTile<ReaderOrientation>>(
            find.byKey(const Key('reader-orientation')),
          )
          .value,
      ReaderOrientation.auto,
    );
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const Key('reader-custom-brightness')),
          )
          .value,
      isFalse,
    );
    expect(find.byKey(const Key('reader-brightness')), findsNothing);
    expect(
      tester
          .widget<InkChoiceTile<ReaderEdgeTap>>(
            find.byKey(const Key('reader-edge-tap')),
          )
          .value,
      ReaderEdgeTap.controls,
    );
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const Key('reader-reverse-edge-taps')),
          )
          .onChanged,
      isNull,
      reason: 'sides only matter once edges turn pages',
    );
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const Key('reader-double-tap-zoom')),
          )
          .value,
      isFalse,
    );
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets('every control persists its choice', (tester) async {
    final harness = await open(tester, 'reader');
    Future<void> tapSwitch(String key) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    await tapSwitch('reader-keep-screen-on');
    await pumpUntil(tester, () => !preferences(harness).reader.keepScreenOn);

    tester
        .widget<InkChoiceTile<ReaderOrientation>>(
          find.byKey(const Key('reader-orientation')),
        )
        .onChanged!(ReaderOrientation.landscape);
    await pumpUntil(
      tester,
      () =>
          preferences(harness).reader.orientation ==
          ReaderOrientation.landscape,
    );

    await tapSwitch('reader-custom-brightness');
    await pumpUntil(
      tester,
      () => preferences(harness).reader.brightness != null,
    );
    expect(
      preferences(harness).reader.brightness,
      ReaderDeviceSettingsInitialBrightness.value,
    );
    expect(find.byKey(const Key('reader-brightness')), findsOneWidget);
    await tapSwitch('reader-custom-brightness');
    await pumpUntil(
      tester,
      () => preferences(harness).reader.brightness == null,
    );
    expect(find.byKey(const Key('reader-brightness')), findsNothing);

    tester
        .widget<InkChoiceTile<ReaderEdgeTap>>(
          find.byKey(const Key('reader-edge-tap')),
        )
        .onChanged!(ReaderEdgeTap.turnPage);
    await pumpUntil(
      tester,
      () => preferences(harness).reader.edgeTap == ReaderEdgeTap.turnPage,
    );
    await tester.pumpAndSettle();
    await tapSwitch('reader-reverse-edge-taps');
    await pumpUntil(tester, () => preferences(harness).reader.reverseEdgeTaps);
    await tapSwitch('reader-double-tap-zoom');
    await pumpUntil(tester, () => preferences(harness).reader.doubleTapZoom);

    final saved = preferences(harness).reader;
    expect(saved.keepScreenOn, isFalse);
    expect(saved.orientation, ReaderOrientation.landscape);
    expect(saved.brightness, isNull);
    // Unrelated preferences are untouched.
    expect(preferences(harness).textScale, 1);
    expect(preferences(harness).appearance, AppAppearance.system);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets('a saved custom brightness shows its slider', (tester) async {
    final harness = await open(
      tester,
      'reader',
      initial: const UiPreferences(
        setupCompleted: true,
        locale: 'en',
        reader: ReaderDevicePreferences(brightness: .3),
      ),
    );
    final slider = tester.widget<Slider>(
      find.byKey(const Key('reader-brightness')),
    );
    expect(slider.value, .3);
    expect(slider.min, ReaderDevicePreferences.minBrightness);
    expect(slider.max, 1);
    expect(find.text('30 %'), findsWidgets);
    await harness.close(tester);
  });

  testWidgets(
    'Accessibility offers contrast and touch targets, off by default',
    (tester) async {
      final harness = await open(tester, 'accessibility');
      SwitchListTile tile(String key) =>
          tester.widget<SwitchListTile>(find.byKey(Key(key)));
      await tester.ensureVisible(
        find.byKey(const Key('accessibility-high-contrast')),
      );
      expect(tile('accessibility-high-contrast').value, isFalse);
      expect(tile('accessibility-large-touch-targets').value, isFalse);
      await tester.tap(find.byKey(const Key('accessibility-high-contrast')));
      await pumpUntil(tester, () => preferences(harness).highContrast);
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('accessibility-large-touch-targets')),
      );
      await tester.tap(
        find.byKey(const Key('accessibility-large-touch-targets')),
      );
      await pumpUntil(tester, () => preferences(harness).largeTouchTargets);
      await tester.pumpAndSettle();
      expect(preferences(harness).highContrast, isTrue);
      expect(tile('accessibility-high-contrast').value, isTrue);
      expect(tile('accessibility-large-touch-targets').value, isTrue);
      // The live theme follows without a restart.
      final theme = Theme.of(
        tester.element(find.byKey(const Key('accessibility-high-contrast'))),
      );
      expect(theme.colorScheme.onSurface, anyOf(Colors.black, Colors.white));
      expect(theme.listTileTheme.minTileHeight, 56);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );
}

/// Mirrors the page's documented starting value for the custom slider.
abstract final class ReaderDeviceSettingsInitialBrightness {
  static const value = .6;
}
