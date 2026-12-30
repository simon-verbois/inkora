import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/features/settings/data/ui_preferences_store.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/features/settings/presentation/appearance_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/ui_harness.dart';

void main() {
  for (final size in [const Size(320, 640), const Size(1200, 800)]) {
    testWidgets('system, light and dark follow the choice at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final harness = await UiHarness.create(tester);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      final router = harness.container.read(routerProvider);
      router.go('/settings/appearance');
      await tester.pumpAndSettle();
      Future<void> select(String name) async {
        final tile = find.byKey(ValueKey('theme-$name'));
        await Scrollable.ensureVisible(tester.element(tile), alignment: .5);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      Color background() =>
          Theme.of(tester.element(find.byType(AppearancePicker)))
              .scaffoldBackgroundColor;
      Future<UiPreferences> saved() async => (await tester.runAsync(
        () => UiPreferencesStore(harness.database).watch().first,
      ))!;
      expect(find.byType(AppearancePicker), findsOneWidget);
      expect(
        background(),
        InkoraTheme.forAppearance(AppAppearance.light).scaffoldBackgroundColor,
      );
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(
        background(),
        InkoraTheme.forAppearance(AppAppearance.dark).scaffoldBackgroundColor,
      );
      // Picking a theme stops following the system.
      await select('light');
      expect((await saved()).appearance, AppAppearance.light);
      expect(
        background(),
        InkoraTheme.forAppearance(AppAppearance.light).scaffoldBackgroundColor,
      );
      await select('dark');
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(
        background(),
        InkoraTheme.forAppearance(AppAppearance.dark).scaffoldBackgroundColor,
      );
      await select('system');
      expect(
        background(),
        InkoraTheme.forAppearance(AppAppearance.light).scaffoldBackgroundColor,
      );
      expect((await saved()).appearance, AppAppearance.system);
      // Glass effects off leaves no live blur anywhere.
      final effects = find.byKey(const Key('appearance-glass-effects'));
      await Scrollable.ensureVisible(tester.element(effects), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(effects);
      await tester.pumpAndSettle();
      expect((await saved()).glassEffects, isFalse);
      expect(tester.takeException(), isNull);
      expect(tester.layers.whereType<BackdropFilterLayer>(), isEmpty);
      await harness.close(tester);
    });
  }
}
