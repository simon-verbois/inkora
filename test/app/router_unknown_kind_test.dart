import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/widgets/inkora_widgets.dart';
import 'package:inkora/features/library/presentation/catalogue_detail_screen.dart';

import '../support/ui_harness.dart';

void main() {
  for (final location in [
    '/catalogue/unknown/item-a',
    '/reader-parent/series-a/browse/detail/unknown/item-a',
  ]) {
    testWidgets('unknown catalogue kind renders an empty state at $location', (
      tester,
    ) async {
      final harness = await UiHarness.create(tester);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      final router = harness.container.read(routerProvider);
      unawaited(router.push<void>(location));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(CatalogueDetailScreen), findsNothing);
      expect(
        find.widgetWithText(InkEmptyState, 'Unknown catalogue item.'),
        findsOneWidget,
      );
      await harness.close(tester);
    });
  }

  testWidgets('reader-parent detail still opens known kinds', (tester) async {
    final harness = await UiHarness.create(tester);
    addTearDown(() => harness.close(tester));
    await harness.mount(tester);
    final router = harness.container.read(routerProvider);
    unawaited(
      router.pushNamed<void>(
        'reader-parent-catalogue-detail',
        pathParameters: {
          'id': 'series-a',
          'kind': 'series',
          'itemId': 'series-a',
        },
      ),
    );
    await tester.pumpAndSettle();
    final detail = tester.widget<CatalogueDetailScreen>(
      find.byType(CatalogueDetailScreen),
    );
    expect(detail.id, 'series-a');
    expect(
      ModalRoute.of(tester.element(find.byType(CatalogueDetailScreen)))!
          .settings
          .name,
      'reader-parent-catalogue-detail',
    );
    await harness.close(tester);
  });
}
