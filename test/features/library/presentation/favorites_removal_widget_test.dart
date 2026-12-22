import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/library/presentation/catalogue_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/home_navigation.dart';
import '../../../support/ui_harness.dart';

void main() {
  for (final size in [const Size(390, 844), const Size(1024, 768)]) {
    testWidgets('navigation and series favorite actions work at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final harness = await UiHarness.create(tester);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      for (final destination in [
        'libraries',
        'downloads',
        'settings',
        'libraries',
      ]) {
        await openHomeDestination(tester, destination);
        await tester.pumpAndSettle();
        expect(
          harness.container
              .read(routerProvider)
              .routeInformationProvider
              .value
              .uri
              .path,
          destination == 'libraries' ? '/' : '/$destination',
        );
      }
      expect(find.byKey(const Key('open-favorites')), findsOneWidget);
      await openHomeDestination(tester, 'libraries');
      await tester.pumpAndSettle();
      final series = find.byWidgetPredicate(
        (widget) => widget is InkCoverTile && widget.item.id == 'series-a',
      );
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      await tester.tap(series);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detail-read')), findsOneWidget);
      expect(find.byTooltip('Add to favorites'), findsOneWidget);
      await tester.tap(find.byKey(const Key('detail-favorite')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove from favorites'), findsOneWidget);
      await tester.tap(find.byKey(const Key('open-favorites')));
      await tester.pumpAndSettle();
      expect(find.text('Moonlit District'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    });
  }
}
