import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/widgets/ink_dropdown.dart';
import 'package:inkora/app/widgets/ink_screen_header.dart';
import 'package:inkora/features/library/presentation/catalogue_detail_screen.dart';
import 'package:inkora/features/library/presentation/library_screen.dart';
import 'package:inkora/features/settings/application/ui_preferences_provider.dart';
import 'package:inkora/features/settings/data/ui_preferences_store.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/reader/domain/gesture_zones.dart';
import 'package:inkora/reader/presentation/reader_gesture_guard.dart';
import 'package:inkora/reader/presentation/reader_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/reader_preferences.dart';
import '../../support/ui_harness.dart';

void main({bool includeLifecycle = true}) {
  for (final size in [const Size(390, 844), const Size(1024, 768)]) {
    testWidgets(
      'reader system back restores its series and the previous page at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final harness = await UiHarness.create(tester);
        addTearDown(() => harness.close(tester));
        await harness.mount(tester);
        final router = harness.container.read(routerProvider);
        router.go('/');
        await tester.pumpAndSettle();
        unawaited(router.push<void>('/catalogue/series/series-a'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('detail-read')));
        await tester.pumpAndSettle();
        expect(find.byType(ReaderScreen), findsOneWidget);
        expect(find.byKey(const Key('open-settings')), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(ReaderScreen), findsNothing);
        expect(find.byType(CatalogueDetailScreen), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, '/');
        expect(find.byType(CatalogueDetailScreen), findsNothing);
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }
  testWidgets(
    'first-run setup follows login and completes with durable configuration',
    (tester) async {
      final harness = await UiHarness.create(tester);
      addTearDown(() => harness.close(tester));
      await tester.runAsync(
        () => UiPreferencesStore(harness.database).save(
          // Keep English assertions independent of the device's system locale.
          const UiPreferences(locale: 'en'),
        ),
      );
      await harness.mount(tester);
      expect(
        harness.container
            .read(routerProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '/setup',
      );
      expect(find.byType(InkScreenHeader), findsNothing);
      for (var step = 0; step < 7; step++) {
        if (step == 0) {
          await tester.scrollUntilVisible(
            find.byKey(const Key('setup-next')),
            200,
            scrollable: find.descendant(
              of: find.byKey(const Key('setup-introduction-scroll')),
              matching: find.byType(Scrollable),
            ),
          );
        }
        await tester.ensureVisible(find.byKey(const Key('setup-next')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('setup-next')));
        await tester.pumpAndSettle();
        expect(
          harness.container.read(uiPreferencesProvider).requireValue.setupStep,
          step + 1,
        );
      }
      await tester.tap(find.byKey(const Key('setup-next')));
      await tester.pumpAndSettle();
      expect(
        harness.container
            .read(routerProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '/',
      );
      final saved = await tester.runAsync(
        () => UiPreferencesStore(harness.database).watch().first,
      );
      expect(saved!.setupCompleted, true);
      expect(saved.setupStep, 7);
      await harness.close(tester);
    },
  );
  testWidgets(
    'reserved edges do not deliver reader drags while the central area does',
    (tester) async {
      var drags = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 400,
            height: 600,
            child: ReaderGestureGuard(
              zones: const GestureZones(left: 32, right: 32),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: (_) => drags++,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      await tester.dragFrom(const Offset(4, 200), const Offset(100, 0));
      await tester.pump();
      expect(drags, 0);
      await tester.dragFrom(const Offset(200, 200), const Offset(100, 0));
      await tester.pump();
      expect(drags, greaterThan(0));
    },
  );
  testWidgets(
    'custom gesture preset saves once and repeated unchanged Save skips writes',
    (tester) async {
      final harness = await UiHarness.create(tester);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      harness.container.read(routerProvider).go('/settings/gestures');
      await tester.pumpAndSettle();
      final before = harness.container
          .read(uiPreferencesProvider)
          .requireValue
          .gestures;
      var changes = 0;
      final listener = harness.container.listen(
        uiPreferencesProvider,
        (_, _) => changes++,
      );
      addTearDown(listener.close);
      await chooseGesturePreset(tester, 'custom');
      final save = find.byKey(const Key('gesture-custom-save'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<InkDropdown<GesturePreset>>(
              find.byType(InkDropdown<GesturePreset>),
            )
            .value,
        GesturePreset.custom,
      );
      expect(
        harness.container
            .read(uiPreferencesProvider)
            .requireValue
            .gestures
            .left,
        before.left,
      );
      expect(changes, 1);
      changes = 0;
      await tester.tap(find.byKey(const Key('gesture-custom-edit')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<InkDropdown<GesturePreset>>(
              find.byType(InkDropdown<GesturePreset>),
            )
            .value,
        GesturePreset.custom,
      );
      expect(changes, 0);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets('gesture popup saves a draft without rebuilding the app', (
    tester,
  ) async {
    final harness = await UiHarness.create(tester);
    addTearDown(() => harness.close(tester));
    await harness.mount(tester);
    harness.container.read(routerProvider).go('/settings/gestures');
    await tester.pumpAndSettle();
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    await chooseGesturePreset(tester, 'custom');
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(find.byType(Slider).first);
    slider.onChanged!(32);
    slider.onChanged!(40);
    slider.onChanged!(48);
    await tester.pump();
    final store = UiPreferencesStore(harness.database);
    expect(
      (await tester.runAsync(() => store.watch().first))!.gestures.left,
      16,
    );
    await tester.ensureVisible(find.byKey(const Key('gesture-custom-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gesture-custom-save')));
    await tester.pumpAndSettle();
    expect(
      (await tester.runAsync(() => store.watch().first))!.gestures.left,
      48,
    );
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)), same(app));
    await harness.close(tester);
  });
  if (includeLifecycle) {
    testWidgets('Home stops polling offstage and in the background', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final harness = await UiHarness.create(tester);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      // The state class is private to the library screen; read its
      // @visibleForTesting getter through one checked dynamic access.
      final State<StatefulWidget> state = tester.state(
        find.byType(LibraryScreen),
      );
      bool pollingActive() => (state as dynamic).pollingActive as bool;
      expect(pollingActive(), isTrue);
      harness.container.read(routerProvider).go('/settings');
      await tester.pumpAndSettle();
      expect(pollingActive(), isFalse);
      harness.container.read(routerProvider).go('/');
      await tester.pumpAndSettle();
      expect(pollingActive(), isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(pollingActive(), isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(pollingActive(), isTrue);
      await harness.close(tester);
    });
  }
}
