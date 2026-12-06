import 'dart:async';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/inkora_page.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/theme/inkora_motion.dart';
import 'package:inkora/app/theme/inkora_page_transitions.dart';
import 'package:inkora/features/connection/domain/session.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/features/settings/presentation/settings_workspace.dart';
import 'package:inkora/reader/presentation/reader_settings_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../support/connection_fakes.dart';
import '../support/ui_harness.dart';

class _DeferredSessionStore extends MemorySessionStore {
  final pending = Completer<List<SavedSession>>();
  int reads = 0;

  @override
  Future<List<SavedSession>> savedSessions() {
    reads++;
    return pending.future;
  }
}

void _window(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main({bool checkOpeningFrames = true}) {
  testWidgets(
    'wide Settings paints both panes during the same transition',
    (tester) async {
      _window(tester, const Size(1280, 800));
      final harness = await UiHarness.create(
        tester,
        preferences: const UiPreferences(appearance: AppAppearance.amoled),
        resumeEntries: const [],
      );
      addTearDown(() => harness.close(tester));
      const capture = Key('wide-settings-transition');
      await harness.mount(tester, captureKey: capture);
      await tester.tap(find.byKey(const Key('open-settings')));
      await tester.pump();
      await tester.pump();

      final workspace = find.byType(SettingsWorkspace);
      final sidebar = find.byKey(const Key('settings-category-servers'));
      final card = find.byKey(ValueKey(savedSession.accountId));
      for (final pane in [sidebar, card]) {
        expect(find.ancestor(of: pane, matching: workspace), findsOneWidget);
      }
      final route = ModalRoute.of(tester.element(workspace))!;
      Future<(int, int)> panePixels() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(capture),
        );
        final sidebarBounds = tester.getRect(sidebar);
        final cardBounds = tester.getRect(card);
        final left = Offset(sidebarBounds.right - 12, sidebarBounds.center.dy);
        final right = cardBounds.center.translate(50, 0);
        final backgroundY = tester.getTopLeft(workspace).dy + 4;
        return (await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            int brightness(Offset point) {
              final offset =
                  4 * (point.dy.floor() * image.width + point.dx.floor());
              return bytes.getUint8(offset) +
                  bytes.getUint8(offset + 1) +
                  bytes.getUint8(offset + 2);
            }

            int contrast(Offset point) =>
                (brightness(point) - brightness(Offset(point.dx, backgroundY)))
                    .abs();

            return (contrast(left), contrast(right));
          } finally {
            image.dispose();
          }
        }))!;
      }

      final opening = <(int, int)>[];
      for (final delta in [30, 30, 30]) {
        await tester.pump(Duration(milliseconds: delta));
        expect(route.animation!.status, AnimationStatus.forward);
        opening.add(await panePixels());
      }
      await tester.pumpAndSettle();
      final settled = await panePixels();
      expect(settled.$1, greaterThan(0));
      expect(settled.$2, greaterThan(0));
      for (final frame in opening) {
        final left = frame.$1 / settled.$1;
        final right = frame.$2 / settled.$2;
        expect(left, greaterThan(.33));
        expect(right, greaterThan(.33));
      }
      await harness.close(tester);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
    skip: !checkOpeningFrames,
  );

  testWidgets(
    'wide Settings holds the restored server slot during a cold read',
    (tester) async {
      _window(tester, const Size(1280, 800));
      final store = _DeferredSessionStore()..saved = savedSession;
      final harness = await UiHarness.create(
        tester,
        sessionStore: store,
        resumeEntries: const [],
      );
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      expect(store.reads, 1);
      await tester.tap(find.byKey(const Key('open-settings')));
      await tester.pump();
      await tester.pump();
      final active = find.byKey(ValueKey(savedSession.accountId));
      expect(find.byKey(const Key('settings-sidebar')), findsOneWidget);
      expect(active, findsOneWidget);
      final card = tester.element(active);
      await tester.pumpAndSettle();
      final activeBounds = tester.getRect(active);

      final other = SavedSession(
        endpoint: savedSession.endpoint,
        user: const KomgaUser(
          id: 'other',
          email: 'other@example.test',
          roles: {},
        ),
        credentials: savedSession.credentials,
      );
      store.pending.complete([other, savedSession]);
      await tester.pumpAndSettle();
      expect(tester.element(active), same(card));
      expect(tester.getRect(active), activeBounds);
      expect(find.byKey(ValueKey(other.accountId)), findsOneWidget);
      expect(store.reads, 1);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open-settings')));
      await tester.pump();
      await tester.pump();
      expect(active, findsOneWidget);
      expect(find.byKey(ValueKey(other.accountId)), findsOneWidget);
      expect(store.reads, 1);
      await harness.close(tester);
    },
  );

  for (final reduced in [false, true]) {
    testWidgets('compact Home closes the menu before navigation ($reduced)', (
      tester,
    ) async {
      _window(tester, const Size(320, 760));
      final harness = await UiHarness.create(
        tester,
        preferences: UiPreferences(reduceMotion: reduced),
        resumeEntries: const [],
      );
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      final router = harness.container.read(routerProvider);
      final menu = find.byKey(const Key('home-menu'));
      final item = find.byKey(const Key('home-menu-settings'));
      final workspace = find.byType(SettingsWorkspace);

      await tester.tap(menu);
      await tester.pump();
      expect(item.hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(item, findsNothing);
      expect(router.routeInformationProvider.value.uri.path, '/');

      await tester.tap(menu);
      await tester.pump();
      await tester.tap(item);
      await tester.pump();
      expect(item, findsNothing);
      await tester.pump();
      await tester.pump();
      final route = ModalRoute.of(tester.element(workspace))!;
      expect(item, findsNothing);
      expect(
        route.animation!.status,
        reduced ? AnimationStatus.completed : AnimationStatus.forward,
      );
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/');
      await harness.close(tester);
    });
  }

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('Settings routes use the platform transition on $platform', (
      tester,
    ) async {
      _window(tester, const Size(390, 844));
      final harness = await UiHarness.create(tester, resumeEntries: const []);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      await tester.tap(find.byKey(const Key('open-settings')));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(SettingsWorkspace));
      final route = ModalRoute.of(context)! as TransitionRoute<void>;
      final builder = Theme.of(context)
          .pageTransitionsTheme
          .builders[platform]!;
      expect(route.settings, isA<InkoraPage<void>>());
      if (platform == TargetPlatform.android) {
        expect(builder, isA<InkoraPageTransitionsBuilder>());
        expect(route.transitionDuration, InkoraMotion.route);
        expect(route.reverseTransitionDuration, InkoraMotion.routeReverse);
      } else {
        expect(builder, isA<CupertinoPageTransitionsBuilder>());
        expect(route.transitionDuration, builder.transitionDuration);
        expect(
          route.reverseTransitionDuration,
          builder.reverseTransitionDuration,
        );
      }
      await harness.close(tester);
    }, variant: TargetPlatformVariant({platform}));
  }

  for (final section in ['quality', 'reading-defaults']) {
    testWidgets('$section builds its editor on the first page frame', (
      tester,
    ) async {
      _window(tester, const Size(390, 844));
      final harness = await UiHarness.create(tester, resumeEntries: const []);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      final router = harness.container.read(routerProvider);
      router.go('/settings');
      await tester.pumpAndSettle();
      unawaited(router.push<void>('/settings/$section'));
      await tester.pump();
      await tester.pump();
      final editor = find.byType(ReaderSettingsSheet);
      expect(editor, findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpAndSettle();
      expect(editor, findsOneWidget);
      await harness.close(tester);
    });
  }
}
