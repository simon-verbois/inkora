import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../features/library/series_detail_widget_test.dart'
    show openSeries, row, showVolumeList, showVolumes;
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
      await expectAccessibilityGuidelines(tester);
      if (size.width < 840) await showVolumes(tester);
      // A row half under the toolbar is not a small touch target.
      await Scrollable.ensureVisible(tester.element(row('v1')), alignment: .5);
      await tester.pumpAndSettle();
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
      await Scrollable.ensureVisible(tester.element(row('v1')), alignment: .5);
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
}
