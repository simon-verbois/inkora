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
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => Scaffold(
            appBar: AppBar(
              actions: [VolumeOptionsButton(controller: controller)],
            ),
            floatingActionButton: controller.selecting
                ? VolumeFloatingTools(controller: controller)
                : null,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [320.0, 390.0, 780.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('volume toolbar and selection exit at $width/$scale', (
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
        final options = find.byKey(const Key('volume-options'));
        expect(options.hitTestable(), findsOneWidget);
        expect(tester.getSize(options).shortestSide, greaterThanOrEqualTo(48));
        expect(tester.getRect(options).right, lessThanOrEqualTo(width));
        expect(find.byType(VolumeFloatingTools), findsNothing);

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
        expect(options, findsNothing);
        await tester.tap(find.byKey(const Key('volume-select')));
        await tester.pumpAndSettle();
        expect(controller.selecting, isFalse);
        expect(options.hitTestable(), findsOneWidget);
        expect(find.byType(VolumeFloatingTools), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
