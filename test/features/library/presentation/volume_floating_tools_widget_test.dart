import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/features/library/presentation/volume_browser.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/localized_app.dart';

Future<void> mountTools(
  WidgetTester tester,
  VolumeBrowserController controller, {
  double width = 390,
  double scale = 1,
  String locale = 'en',
}) async {
  tester.view.physicalSize = Size(width, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    localizedApp(
      theme: InkoraTheme.forest(),
      locale: Locale(locale),
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 700),
          textScaler: TextScaler.linear(scale),
        ),
        child: Scaffold(
          floatingActionButton: VolumeFloatingTools(controller: controller),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [320.0, 390.0, 780.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('volume tools float and open menus at $width/$scale', (
        tester,
      ) async {
        final controller = VolumeBrowserController();
        addTearDown(controller.dispose);
        await mountTools(
          tester,
          controller,
          width: width,
          scale: scale,
          locale: 'de',
        );
        final filters = find.byKey(const Key('volume-quick-filters'));
        final options = find.byKey(const Key('volume-options'));
        for (final button in [filters, options]) {
          expect(button.hitTestable(), findsOneWidget);
          expect(tester.getSize(button), const Size.square(52));
          expect(tester.getRect(button).right, lessThanOrEqualTo(width));
        }
        expect(
          tester.getCenter(filters).dy,
          lessThan(tester.getCenter(options).dy),
        );
        expect(
          tester.widget<Badge>(find.byType(Badge)).isLabelVisible,
          isFalse,
        );

        // Filters: a checked menu of the four reading states.
        await tester.tap(filters);
        await tester.pumpAndSettle();
        expect(find.byType(MenuItemButton), findsNWidgets(4));
        for (final filter in VolumeFilter.values) {
          final item = find.byKey(ValueKey('volume-filter-${filter.name}'));
          expect(item.hitTestable(), findsOneWidget);
          expect(tester.getRect(item).right, lessThanOrEqualTo(width));
        }
        await tester.tap(find.byKey(const ValueKey('volume-filter-unread')));
        await tester.pumpAndSettle();
        expect(controller.filter, VolumeFilter.unread);
        expect(find.byType(MenuItemButton), findsNothing);
        expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);

        // Options: view, order, selection.
        await tester.tap(options);
        await tester.pumpAndSettle();
        expect(find.byType(MenuItemButton), findsNWidgets(3));
        await tester.tap(find.byKey(const Key('volume-view')));
        await tester.pumpAndSettle();
        expect(controller.grid, isTrue);
        await tester.tap(options);
        await tester.pumpAndSettle();
        expect(find.text(AppStrings('de').text('Show list')), findsOneWidget);
        await tester.tap(find.byKey(const Key('volume-order')));
        await tester.pumpAndSettle();
        expect(controller.descending, isTrue);
        await tester.tap(options);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('volume-select')));
        await tester.pumpAndSettle();
        expect(controller.selecting, isTrue);

        // Selection mode keeps one button that leaves it.
        expect(filters, findsNothing);
        expect(options, findsNothing);
        await tester.tap(find.byKey(const Key('volume-select')));
        await tester.pumpAndSettle();
        expect(controller.selecting, isFalse);
        expect(filters.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
