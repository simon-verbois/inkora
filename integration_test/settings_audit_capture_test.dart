import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/settings/data/ui_preferences_store.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/offline/application/background_transfer.dart';
import 'package:inkora/offline/application/offline_coordinator.dart';
import 'package:inkora/offline/data/download_scheduler.dart';
import 'package:inkora/offline/data/download_store.dart';
import 'package:inkora/offline/data/progress_store.dart';
import 'package:inkora/offline/data/progress_sync.dart';
import 'package:inkora/reader/data/page_network_gate.dart';
import 'package:inkora/reader/data/reader_asset_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/offline/progress_sync_test.dart' show FakeRemote;
import '../test/support/connection_fakes.dart';
import '../test/support/ui_harness.dart';

/// Audit capture: every settings page, scrolled from top to bottom, one
/// screenshot per viewport. Fictional fixture only. Each segment logs
/// `AUDIT_SEG name offset top bottom` so the segments can be stitched.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('capture every settings page on Android', (tester) async {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    final root = await Directory.systemTemp.createTemp('inkora-audit-');
    OfflineCoordinator? offline;
    final harness = await UiHarness.create(
      tester,
      preferences: const UiPreferences(
        locale: 'en',
        appearance: AppAppearance.light,
      ),
      offlineFactory: (database) {
        final store = DownloadStore(
          database,
          savedSession.accountId,
          Directory('${root.path}/staging'),
        );
        final assets = ReaderAssetStore(
          database,
          Directory('${root.path}/cache'),
          Directory('${root.path}/downloads'),
        );
        final gate = PageNetworkGate();
        return offline = OfflineCoordinator(
          store,
          assets,
          savedSession,
          DownloadScheduler(
            store,
            assets,
            gate,
            loadManifest: (_, _) => throw StateError('fixture'),
            transfer: (_, _, _, _, _) => throw StateError('fixture'),
            isCurrent: () => true,
          ),
          ProgressSync(
            ProgressStore(database, savedSession.accountId),
            FakeRemote(),
            gate,
            isCurrent: () => true,
          ),
          BackgroundTransfer(),
          () => true,
        );
      },
    );
    addTearDown(() async {
      await harness.close(tester);
      offline?.close();
      await root.delete(recursive: true);
      await SystemChrome.setPreferredOrientations([]);
    });
    await harness.mount(tester);
    await binding.convertFlutterSurfaceToImage();
    final router = harness.container.read(routerProvider);

    ScrollableState? mainScrollable() {
      ScrollableState? best;
      for (final element in find.byType(Scrollable).evaluate()) {
        final state = (element as StatefulElement).state as ScrollableState;
        if (axisDirectionToAxis(state.axisDirection) != Axis.vertical) continue;
        final box = element.renderObject;
        if (box is! RenderBox || !box.attached || !box.hasSize) continue;
        final position = state.position;
        if (!position.hasPixels) continue;
        if (best == null ||
            position.viewportDimension > best.position.viewportDimension) {
          best = state;
        }
      }
      return best;
    }

    Future<void> captureScrolled(String name) async {
      await tester.pumpAndSettle();
      var index = 0;
      while (true) {
        final scrollable = mainScrollable();
        final position = scrollable?.position;
        final box = scrollable?.context.findRenderObject() as RenderBox?;
        final topLeft = box?.localToGlobal(Offset.zero) ?? Offset.zero;
        final shot = '$name-s${(++index).toString().padLeft(2, '0')}';
        await binding.takeScreenshot(shot);
        debugPrint(
          'AUDIT_SEG $shot ${position?.pixels.round() ?? 0} '
          '${topLeft.dy.round()} '
          '${(topLeft.dy + (box?.size.height ?? 0)).round()} '
          '${position?.maxScrollExtent.round() ?? 0} '
          '${tester.view.devicePixelRatio}',
        );
        if (position == null ||
            position.pixels >= position.maxScrollExtent - 1 ||
            index > 12) {
          break;
        }
        position.jumpTo(
          (position.pixels + position.viewportDimension * 0.85).clamp(
            0,
            position.maxScrollExtent,
          ),
        );
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    }

    Future<void> visit(String name, String path) async {
      unawaited(router.push<void>(path));
      await tester.pumpAndSettle();
      await captureScrolled(name);
      router.pop();
      await tester.pumpAndSettle();
    }

    router.go('/settings');
    await tester.pumpAndSettle();
    await captureScrolled('00-index');
    var n = 1;
    for (final id in const [
      'servers',
      'reading',
      'reader',
      'gestures',
      'quality',
      'appearance',
      'library-display',
      'language',
      'accessibility',
      'downloads',
      'transfer',
      'diagnostics',
      'about',
    ]) {
      await visit('${(n++).toString().padLeft(2, '0')}-$id', '/settings/$id');
    }
    await visit(
      '${(n++).toString().padLeft(2, '0')}-library-defaults-a',
      '/settings/library-defaults/library-a',
    );
    await visit(
      '${(n++).toString().padLeft(2, '0')}-library-defaults-global',
      '/settings/reading-defaults',
    );

    // Servers dialogs.
    unawaited(router.push<void>('/settings/servers'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-server')));
    await tester.pumpAndSettle();
    await captureScrolled('13-servers-add-dialog');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Libraries to display'));
    await tester.pumpAndSettle();
    await captureScrolled('14-servers-libraries-dialog');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit connection'));
    await tester.pumpAndSettle();
    await captureScrolled('15-servers-edit-dialog');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();

    // Large text (150 %) on the densest pages.
    await harness.mount(tester, textScale: 1.5);
    await tester.pumpAndSettle();
    router.go('/settings');
    await tester.pumpAndSettle();
    await captureScrolled('20-large-index');
    for (final id in const [
      'appearance',
      'quality',
      'diagnostics',
      'servers',
      'downloads',
      'reader',
    ]) {
      await visit('21-large-$id', '/settings/$id');
    }

    // Dark theme on the pages most affected by contrast.
    await harness.mount(tester);
    await UiPreferencesStore(harness.database).save(
      const UiPreferences(
        locale: 'en',
        appearance: AppAppearance.dark,
        setupCompleted: true,
      ),
    );
    await tester.pumpAndSettle();
    router.go('/settings');
    await tester.pumpAndSettle();
    await captureScrolled('30-dark-index');
    for (final id in const [
      'appearance',
      'reader',
      'accessibility',
      'downloads',
      'library-display',
    ]) {
      await visit('31-dark-$id', '/settings/$id');
    }
  });
}
