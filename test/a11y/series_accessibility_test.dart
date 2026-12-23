import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/theme/inkora_motion.dart';
import 'package:material_ui/material_ui.dart';

import '../features/library/series_detail_widget_test.dart'
    show openSeries, row, showAbout, showVolumeList, showVolumes;
import '../support/accessibility.dart';
import '../support/volume_tools.dart';

void main() {
  for (final (size, scale) in [
    (const Size(390, 844), 1.0),
    (const Size(390, 844), 2.0),
    (const Size(800, 1280), 1.0),
    (const Size(1280, 800), 1.0),
    (const Size(1280, 800), 2.0),
  ]) {
    testWidgets('series page, grid and selection meet guidelines at '
        '$size/$scale', (tester) async {
      final harness = await openSeries(tester, size: size, textScale: scale);
      final semantics = tester.ensureSemantics();
      if (scale > 1.5 && size.width < 840) {
        // Check the header separately from the rows clipped by the viewport.
        await showAbout(tester);
      }
      await expectAccessibilityGuidelines(tester);
      if (size.width < 840) await showVolumes(tester);
      await expectAccessibilityGuidelines(tester);
      await showVolumeList(tester);
      // Volume rows: one combined label, button role, menu as custom actions.
      await tester.ensureVisible(row('v3'));
      await tester.pumpAndSettle();
      final data = semanticsDataOf(
        tester,
        find.descendant(of: row('v3'), matching: find.byType(InkWell)).first,
      );
      expect(data.label, contains('Moonlit District 03'));
      expect(data.label, contains('In progress'));
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.customSemanticsActionIds, isNotEmpty);
      // Selection mode exposes the selected state of each row.
      await tapVolumeOption(tester, 'volume-select');
      await tester.pumpAndSettle();
      // Centre a row so none is cut by the pinned bar or the viewport edge.
      await Scrollable.ensureVisible(tester.element(row('v3')), alignment: .5);
      await tester.pumpAndSettle();
      await expectAccessibilityGuidelines(tester);
      await tester.tap(find.byKey(const Key('selection-close')).first);
      await tester.pumpAndSettle();
      if (scale <= 1.5) {
        await tapVolumeOption(tester, 'volume-view');
        await tester.pumpAndSettle();
        await expectAccessibilityGuidelines(tester);
      }
      semantics.dispose();
      await harness.close(tester);
    });
  }

  testWidgets('series tabs slide both views beneath the fixed tab strip', (
    tester,
  ) async {
    final harness = await openSeries(tester);
    final tab = find.byKey(const Key('series-tab-about'));
    await tester.ensureVisible(tab);
    await tester.pumpAndSettle();
    final strip = find.byKey(const Key('series-tabs'));
    final bounds = tester.getRect(strip);
    await tester.tap(tab);
    await tester.pump();
    await tester.pump(InkoraMotion.navigationViewport ~/ 2);
    expect(find.byKey(const Key('series-outgoing-tab')), findsOneWidget);
    expect(tester.getRect(strip), bounds);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('series-outgoing-tab')), findsNothing);
    expect(find.byKey(const Key('series-about')), findsOneWidget);
    await harness.close(tester);
  });

  testWidgets('phone tabs announce selection and switch without animation '
      'under reduced motion', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final harness = await openSeries(tester);
    final semantics = tester.ensureSemantics();
    await tester.pump();
    final about = find.byKey(const Key('series-tab-about'));
    final volumes = find.byKey(const Key('series-tab-volumes'));
    expect(
      semanticsDataOf(tester, volumes).flagsCollection.isSelected,
      Tristate.isTrue,
    );
    expect(
      semanticsDataOf(tester, about).flagsCollection.isSelected,
      isNot(Tristate.isTrue),
    );
    await tester.ensureVisible(about);
    await tester.pumpAndSettle();
    await tester.tap(about);
    await tester.pump();
    final controller =
        DefaultTabController.maybeOf(tester.element(about)) ??
        tester.widget<TabBar>(find.byKey(const Key('series-tabs'))).controller!;
    // No intermediate frames: the indicator is already on About.
    expect(controller.animation!.value, 1);
    expect(controller.indexIsChanging, isFalse);
    await tester.pumpAndSettle();
    expect(
      semanticsDataOf(tester, about).flagsCollection.isSelected,
      Tristate.isTrue,
    );
    semantics.dispose();
    await harness.close(tester);
  });
}
