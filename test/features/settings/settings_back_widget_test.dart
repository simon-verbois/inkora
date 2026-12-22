import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/connection/presentation/connection_screen.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/features/settings/presentation/servers_screen.dart';
import 'package:inkora/features/settings/presentation/settings_screen.dart';
import 'package:inkora/features/settings/presentation/settings_workspace.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/home_navigation_widget_test.dart' show backEvent;
import '../../support/home_navigation.dart';
import '../../support/ui_harness.dart';

void main() {
  for (final wide in [false, true]) {
    for (final method in ['button', 'system', 'gesture']) {
      testWidgets('settings category Back: wide=$wide/$method', (tester) async {
        tester.view.physicalSize = wide
            ? const Size(1280, 800)
            : const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final harness = await UiHarness.create(tester, resumeEntries: const []);
        addTearDown(() => harness.close(tester));
        await harness.mount(tester);
        final router = harness.container.read(routerProvider);
        router.go('/settings');
        await tester.pumpAndSettle();
        final back = find.byKey(const Key('settings-page-back'));
        expect(back, findsNothing);
        if (wide) {
          // The bottom bar takes room below the category list.
          await tester.scrollUntilVisible(
            find.byKey(const Key('settings-category-language')),
            120,
            scrollable: find
                .descendant(
                  of: find.byKey(const Key('settings-sidebar')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('settings-category-language')));
        } else {
          unawaited(router.push<void>('/settings/language'));
        }
        await tester.pumpAndSettle();
        final workspace = tester.state(find.byType(SettingsWorkspace));
        expect(
          find.byType(SettingsScreen, skipOffstage: false),
          findsNWidgets(wide ? 1 : 2),
        );
        if (method == 'button') {
          expect(tester.getSize(back).shortestSide, greaterThanOrEqualTo(48));
          await tester.tap(back);
        } else if (method == 'system') {
          await tester.binding.handlePopRoute();
        } else {
          final bounds = tester.getRect(find.byType(SettingsWorkspace));
          expect(await backEvent(tester, 'startBackGesture'), isTrue);
          await backEvent(tester, 'updateBackGestureProgress');
          await tester.pump();
          await backEvent(tester, 'cancelBackGesture');
          await tester.pumpAndSettle();
          expect(tester.getRect(find.byType(SettingsWorkspace)), bounds);
          expect(
            router.routerDelegate.currentConfiguration.last.matchedLocation,
            '/settings/language',
          );
          expect(tester.state(find.byType(SettingsWorkspace)), same(workspace));
          expect(await backEvent(tester, 'startBackGesture'), isTrue);
          await backEvent(tester, 'updateBackGestureProgress');
          await tester.pump();
          await backEvent(tester, 'commitBackGesture');
        }
        await tester.pumpAndSettle();
        expect(
          router.routeInformationProvider.value.uri.path,
          wide && method != 'button' ? '/' : '/settings',
        );
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      });
    }

    testWidgets('About Back returns to the Settings menu (wide=$wide)', (
      tester,
    ) async {
      tester.view.physicalSize = wide
          ? const Size(1280, 800)
          : const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final harness = await UiHarness.create(tester, resumeEntries: const []);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      final router = harness.container.read(routerProvider);
      if (wide) {
        router.go('/settings');
        await tester.pumpAndSettle();
        final sidebar = find.descendant(
          of: find.byKey(const Key('settings-sidebar')),
          matching: find.byType(Scrollable),
        );
        final entry = find.byKey(const Key('settings-category-about'));
        await tester.scrollUntilVisible(entry, 300, scrollable: sidebar);
        await tester.drag(sidebar, const Offset(0, -2000));
        await tester.pumpAndSettle();
        await tester.tap(entry);
        await tester.pumpAndSettle();
      } else {
        await openAbout(tester);
      }
      final back = find.byKey(const Key('settings-page-back'));
      expect(back, findsOneWidget);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/settings');
      if (!wide) {
        final row = find.byKey(const Key('settings-entry-about'));
        final navigation = find.byKey(const Key('open-home'));
        expect(row.hitTestable(), findsOneWidget);
        final gap =
            tester.getTopLeft(navigation).dy - tester.getBottomLeft(row).dy;
        expect(gap, greaterThanOrEqualTo(0));
      }
      await harness.close(tester);
    });
  }

  for (final reduceMotion in [false, true]) {
    testWidgets(
      'add server dialog Back stays in settings (reduced=$reduceMotion)',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final harness = await UiHarness.create(
          tester,
          preferences: UiPreferences(reduceMotion: reduceMotion),
          resumeEntries: const [],
        );
        addTearDown(() => harness.close(tester));
        await harness.mount(tester);
        final router = harness.container.read(routerProvider);
        router.go('/settings/servers');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('add-server')));
        await tester.pumpAndSettle();
        expect(find.byType(ConnectionScreen), findsOneWidget);
        expect(find.byType(Dialog), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        expect(
          router.routeInformationProvider.value.uri.path,
          '/settings/servers',
        );
        expect(find.byType(ServersScreen), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, '/');
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }

  testWidgets('wide Settings surface stays opaque during predictive Back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await UiHarness.create(
      tester,
      preferences: const UiPreferences(appearance: AppAppearance.mint),
      resumeEntries: const [],
    );
    addTearDown(() => harness.close(tester));
    const captureKey = Key('settings-back-capture');
    await harness.mount(tester, captureKey: captureKey);
    await openSettings(tester);
    await tester.pumpAndSettle();
    final tile = find.byKey(const Key('settings-category-servers'));
    final sidebar = find.byKey(const Key('settings-sidebar'));
    Future<void> checkSurface() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(captureKey),
      );
      final sidebarBox = tester.renderObject<RenderBox>(sidebar);
      final tileBox = tester.renderObject<RenderBox>(tile);
      final theme = Theme.of(tester.element(sidebar));
      final probes = [
        // The inner sidebar gutter crosses the Home header during the drag.
        (
          sidebarBox.localToGlobal(const Offset(8, 40)),
          theme.scaffoldBackgroundColor,
        ),
        (
          tileBox.localToGlobal(
            Offset(tileBox.size.width - 12, tileBox.size.height / 2),
          ),
          theme.colorScheme.secondaryContainer,
        ),
      ];
      final pixels = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1);
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          return [
            for (final (point, _) in probes)
              Uint8List.fromList(
                data.buffer.asUint8List(
                  (point.dy.floor() * image.width + point.dx.floor()) * 4,
                  4,
                ),
              ),
          ];
        } finally {
          image.dispose();
        }
      });
      for (final (index, (point, expected)) in probes.indexed) {
        final argb = expected.toARGB32();
        expect(pixels![index], [
          (argb >> 16) & 255,
          (argb >> 8) & 255,
          argb & 255,
          argb >> 24,
        ], reason: 'Settings pixel at $point');
      }
    }

    await checkSurface();
    expect(await backEvent(tester, 'startBackGesture'), isTrue);
    await backEvent(tester, 'updateBackGestureProgress');
    await tester.pump();
    await checkSurface();
    await backEvent(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
    await checkSurface();
    expect(await backEvent(tester, 'startBackGesture'), isTrue);
    await backEvent(tester, 'updateBackGestureProgress');
    await tester.pump();
    await checkSurface();
    await backEvent(tester, 'commitBackGesture');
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
    await harness.close(tester);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));
}
