import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/core/network/server_endpoint.dart';
import 'package:inkora/features/connection/application/session_controller.dart';
import 'package:inkora/features/connection/domain/session.dart';
import 'package:inkora/features/connection/presentation/connection_screen.dart';
import 'package:inkora/features/library/data/catalogue_store.dart';
import 'package:inkora/features/library/data/library_visibility_store.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/presentation/catalogue_card.dart';
import 'package:inkora/features/library/presentation/volume_list_tile.dart';
import 'package:inkora/features/settings/presentation/servers_screen.dart';
import 'package:inkora/offline/application/offline_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/catalogue_fakes.dart';
import '../../support/polling.dart';
import '../../support/ui_harness.dart';

void expectCenteredDialog(WidgetTester tester, Finder dialog) {
  expect(dialog, findsOneWidget);
  final screen = tester.element(find.byType(ServersScreen));
  final media = MediaQuery.of(
    Navigator.of(screen, rootNavigator: true).context,
  );
  final safeArea = media.padding.deflateRect(Offset.zero & media.size);
  expect(
    tester.getCenter(dialog),
    within(distance: .01, from: safeArea.center),
  );
  expect(find.byType(BottomSheet), findsNothing);
}

void main() {
  testWidgets(
    'server actions stay right and Add server opens a centered dialog',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      final harness = await UiHarness.create(tester);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      harness.container.read(routerProvider).go('/settings/servers');
      await tester.pumpAndSettle();
      final account = harness.container
          .read(sessionProvider)
          .session!
          .accountId;
      final card = find.byKey(ValueKey(('saved-server', account)));
      final identity = find.byKey(ValueKey(account));
      final actions = find.byKey(ValueKey('server-actions-$account'));
      final add = find.byKey(const Key('add-server'));
      for (final size in [const Size(390, 640), const Size(1280, 800)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        if (size.width < 600) {
          // Too narrow for the identity beside three actions: they stack
          // below it, still aligned right, so the e-mail is never cut mid-word.
          expect(
            tester.getRect(actions).top,
            greaterThanOrEqualTo(tester.getRect(identity).bottom),
          );
        } else {
          expect(tester.getCenter(actions).dy, tester.getCenter(identity).dy);
          expect(tester.getRect(actions).left, tester.getRect(identity).right);
        }
        expect(tester.getRect(actions).right, tester.getRect(card).right - 12);
        expect(tester.getCenter(add).dx, tester.getCenter(card).dx);
        final buttons = find.descendant(
          of: actions,
          matching: find.byType(IconButton),
        );
        expect(buttons.hitTestable(), findsNWidgets(3));
        await tester.tap(add);
        await tester.pumpAndSettle();
        final dialog = find.byType(Dialog);
        expectCenteredDialog(tester, dialog);
        expect(find.byType(ServersScreen), findsOneWidget);
        expect(find.text('Connect another server'), findsOneWidget);
        if (size.width == 390) {
          await tester.enterText(
            find.byKey(const Key('server-url')),
            'https://second.test',
          );
          tester.view.viewInsets = const FakeViewPadding(bottom: 280);
          await tester.pumpAndSettle();
          final save = find.text('Save server');
          await tester.ensureVisible(save);
          await tester.pumpAndSettle();
          expect(save.hitTestable(), findsOneWidget);
        }
        final cancel = find.text('Cancel');
        await tester.ensureVisible(cancel);
        await tester.pumpAndSettle();
        await tester.tap(cancel);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(dialog, findsNothing);
        expect(find.byType(ServersScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await harness.close(tester);
    },
  );

  testWidgets('classic settings drill into pages and add/switch a saved server', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await UiHarness.create(tester);
    addTearDown(() => harness.close(tester));
    await harness.mount(tester);
    final router = harness.container.read(routerProvider);
    router.go('/settings');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('theme-dark')), findsNothing);
    expect(find.text('Sign out'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('settings-entry-servers')));
    await tester.pumpAndSettle();
    expect(find.text('Saved servers'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('add-server')),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ServersScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(find.byKey(const Key('add-server')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-server')));
    await tester.pumpAndSettle();
    expectCenteredDialog(tester, find.byType(Dialog));
    final original = harness.container.read(sessionProvider).session!.accountId;
    await tester.enterText(
      find.byKey(const Key('server-url')),
      'https://second.test/komga',
    );
    await tester.enterText(find.byKey(const Key('secret')), 'second-fixture');
    await tester.ensureVisible(find.text('Save server'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ConnectionScreen>(find.byType(ConnectionScreen)).addServer,
      isTrue,
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Save server'));
      await tester.tap(find.text('Save server'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await pumpAsync(
      tester,
      turns: 6,
      step: const Duration(milliseconds: 30),
      frame: const Duration(milliseconds: 80),
      settle: true,
    );
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Saved servers'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('second.test'),
      160,
      scrollable: find
          .descendant(
            of: find.byType(ServersScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('second.test'), findsOneWidget);
    expect(
      harness.container.read(sessionProvider).session!.accountId,
      original,
    );
    expect(
      await harness.container.read(sessionStoreProvider).savedSessions(),
      hasLength(2),
    );
    await tester.ensureVisible(find.text('second.test'));
    await tester.runAsync(() async {
      await tester.tap(find.text('second.test'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    // A newly mounted catalogue starts real asynchronous SQLite subscriptions.
    // Yield to their completion instead of advancing only the spinner's clock.
    for (var turn = 0; turn < 5; turn++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pumpAndSettle();
    expect(
      harness.container.read(sessionProvider).session!.endpoint.uri.host,
      'second.test',
    );
    expect(
      harness.container
          .read(routerProvider)
          .routeInformationProvider
          .value
          .uri
          .path,
      '/',
    );
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets(
    'server edit popup cancels without writes and saves verified replacement credentials',
    (tester) async {
      tester.view.physicalSize = const Size(390, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final harness = await UiHarness.create(tester);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      final router = harness.container.read(routerProvider);
      router.go('/settings/servers');
      await tester.pumpAndSettle();
      final original = harness.container.read(sessionProvider).session!;
      await tester.tap(find.byTooltip('Edit connection'));
      await tester.pumpAndSettle();
      expect(find.byType(ConnectionScreen), findsOneWidget);
      final dialog = find.byType(Dialog);
      expectCenteredDialog(tester, dialog);
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.byKey(const Key('secret')),
                matching: find.byType(EditableText),
              ),
            )
            .obscureText,
        isTrue,
      );
      await tester.enterText(
        find.byKey(const Key('secret')),
        'replacement-fixture',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Cancel').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(
        harness.container.read(sessionProvider).session!.credentials.secret,
        original.credentials.secret,
      );
      await tester.tap(find.byTooltip('Edit connection'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('secret')),
        'replacement-fixture',
      );
      await tester.ensureVisible(find.text('Save server'));
      await tester.tap(find.text('Save server'));
      await settleAsync(tester, delay: const Duration(milliseconds: 100));
      expect(find.byType(ConnectionScreen), findsNothing);
      expect(find.byType(ServersScreen), findsOneWidget);
      expect(
        harness.container.read(sessionProvider).session!.credentials.secret,
        'replacement-fixture',
      );
      await harness.close(tester);
    },
  );

  testWidgets('inactive server library popup edits only its own account', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await UiHarness.create(tester);
    addTearDown(() => harness.close(tester));
    await harness.mount(tester);
    final active = harness.container.read(sessionProvider).session!;
    final second = SavedSession(
      endpoint: ServerEndpoint('https://second.test'),
      user: active.user,
      credentials: active.credentials,
    );
    await tester.runAsync(
      () => harness.container.read(sessionStoreProvider).remember(second),
    );
    harness.container.invalidate(savedSessionsProvider);
    final other = CatalogueStore(harness.database, second.accountId);
    await tester.runAsync(() async {
      await other.stage('other', [
        entry(
          'other-library',
          kind: CatalogueKind.library,
          title: 'Other account shelf',
        ),
      ]);
      await other.publish('other', DateTime.now(), () => true);
    });
    harness.container.read(routerProvider).go('/settings/servers');
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey('server-libraries-${second.accountId}')),
    );
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expectCenteredDialog(tester, dialog);
    expect(find.text('Other account shelf'), findsOneWidget);
    expect(find.text('Manga shelf'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('visible-library-other-library')),
    );
    await tester.pumpAndSettle();
    expect(
      harness.container.read(sessionProvider).session!.accountId,
      active.accountId,
    );
    expect(
      await tester.runAsync(
        () => LibraryVisibilityStore(
          harness.database,
          active.accountId,
        ).payload(),
      ),
      isNull,
    );
    expect(
      await tester.runAsync(
        () => LibraryVisibilityStore(
          harness.database,
          second.accountId,
        ).payload(),
      ),
      '[]',
    );
    await tester.tap(find.widgetWithText(TextButton, 'Close'));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(find.byType(ServersScreen), findsOneWidget);
    await harness.close(tester);
  });

  testWidgets('removing a server offers to delete its kept downloads', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final removed = <String>[];
    final harness = await UiHarness.create(
      tester,
      overrides: [
        accountDownloadCountProvider.overrideWith((ref, accountId) async => 2),
        accountDownloadsRemoverProvider.overrideWithValue((accountId) async {
          removed.add(accountId);
          return 2;
        }),
      ],
    );
    addTearDown(() => harness.close(tester));
    await harness.mount(tester);
    final active = harness.container.read(sessionProvider).session!;
    final second = SavedSession(
      endpoint: ServerEndpoint('https://second.test'),
      user: active.user,
      credentials: active.credentials,
    );
    await tester.runAsync(
      () => harness.container.read(sessionStoreProvider).remember(second),
    );
    harness.container.invalidate(savedSessionsProvider);
    harness.container.read(routerProvider).go('/settings/servers');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove server second.test'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove server'));
    await settleAsync(tester);
    expect(find.text('Remove these downloads?'), findsOneWidget);
    await tester.tap(find.text('Remove downloads'));
    await settleAsync(tester);
    expect(removed, [second.accountId]);
    expect(find.text('Remove these downloads?'), findsNothing);
    expect(
      harness.container.read(sessionProvider).session!.accountId,
      active.accountId,
    );
    await harness.close(tester);
  });

  testWidgets('Library pages stay on series, with volumes inside a series', (
    tester,
  ) async {
    final harness = await UiHarness.create(tester);
    addTearDown(() => harness.close(tester));
    await harness.mount(tester);
    // A library page lists its series; Home lists dashboard sections.
    harness.container.read(routerProvider).go('/library/library-a');
    await tester.pumpAndSettle();
    expect(find.text('Books'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(VolumeListTile),
        matching: find.text('Moonlit District · Volume 3'),
      ),
      findsNothing,
    );
    final cards = tester.widgetList<InkCoverTile>(find.byType(InkCoverTile));
    expect(cards, isNotEmpty);
    expect(
      cards.every((card) => card.item.kind == CatalogueKind.series),
      isTrue,
    );
    await tester.tap(find.text('Moonlit District'));
    await tester.pumpAndSettle();
    expect(find.text('Browse books'), findsNothing);
    await tester.tap(find.byKey(const Key('series-tab-volumes')));
    await tester.pumpAndSettle();
    final volume = find.byKey(const ValueKey('volume-book-a'));
    await tester.scrollUntilVisible(
      volume,
      250,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    // The row shows the volume label; the series name is not repeated.
    expect(
      find.descendant(
        of: volume,
        matching: find.text('Moonlit District · Volume 3'),
      ),
      findsOneWidget,
    );
    expect(find.text('Atlas Nine · Volume 1'), findsNothing);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });
}
