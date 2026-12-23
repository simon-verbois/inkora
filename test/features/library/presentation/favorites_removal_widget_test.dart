import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/library/presentation/catalogue_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/home_navigation.dart';
import '../../../support/ui_harness.dart';

void main() {
  for (final size in [const Size(390, 844), const Size(1024, 768)]) {
    testWidgets('favorites are absent and old links return Home at $size', (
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
      expect(find.byKey(const Key('open-favorites')), findsNothing);
      await openHomeDestination(tester, 'libraries');
      await tester.pumpAndSettle();
      // Series are listed in a library; Home shows sections only.
      await openLibraryChoice(tester);
      await tester.tap(find.byKey(const Key('library-choice-library-a')));
      await tester.pumpAndSettle();
      final series = find.byWidgetPredicate(
        (widget) => widget is InkCoverTile && widget.item.id == 'series-a',
      );
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      await tester.tap(series);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detail-read')), findsOneWidget);
      expect(find.byKey(const Key('detail-favorite')), findsNothing);
      final router = harness.container.read(routerProvider);
      router.go('/favorites');
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/');
      expect(find.byKey(const Key('open-home')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    });
  }
}
