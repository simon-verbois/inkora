import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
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
import '../support/home_navigation.dart';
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
    'wide Settings slides both panes together during the same transition',
    (tester) async {
      _window(tester, const Size(1280, 800));
      final harness = await UiHarness.create(
        tester,
        preferences: const UiPreferences(appearance: AppAppearance.amoled),
        resumeEntries: const [],
      );
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      await openSettings(tester, settle: false);
      await tester.pump();
      await tester.pump();

      final workspace = find.byType(SettingsWorkspace);
      final sidebar = find.byKey(const Key('settings-category-servers'));
      final card = find.byKey(ValueKey(savedSession.accountId));
      for (final pane in [sidebar, card]) {
        expect(find.ancestor(of: pane, matching: workspace), findsOneWidget);
      }
      final opening = <(double, double)>[];
      for (final delta in [120, 30, 30]) {
        await tester.pump(Duration(milliseconds: delta));
        opening.add((
          tester.getTopLeft(sidebar).dx,
          tester.getTopLeft(card).dx,
        ));
      }
      await tester.pumpAndSettle();
      final settled = (
        tester.getTopLeft(sidebar).dx,
        tester.getTopLeft(card).dx,
      );
      for (final frame in opening) {
        final shift = frame.$1 - settled.$1;
        expect(shift, greaterThan(0));
        expect(frame.$2 - settled.$2, closeTo(shift, 1));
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
      await openSettings(tester, settle: false);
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
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await openSettings(tester, settle: false);
      await tester.pump();
      await tester.pump();
      expect(active, findsOneWidget);
      expect(find.byKey(ValueKey(other.accountId)), findsOneWidget);
      expect(store.reads, 1);
      await harness.close(tester);
    },
  );

  for (final reduced in [false, true]) {
    testWidgets('compact Home opens Settings from the bottom bar ($reduced)', (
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
      final workspace = find.byType(SettingsWorkspace);

      expect(find.byKey(const Key('open-settings')), findsOneWidget);
      await openSettings(tester, settle: false);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      // The shell slides the whole workspace; its route has no motion of its own.
      final route = ModalRoute.of(tester.element(workspace))!;
      expect(route.animation!.status, AnimationStatus.completed);
      final pane = find.byKey(const ValueKey('settings-category-pane'));
      expect(tester.getTopLeft(pane).dx, reduced ? 0 : greaterThan(0));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/settings');
      await tester.binding.handlePopRoute();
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
      unawaited(harness.container.read(routerProvider).push<void>('/settings'));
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
