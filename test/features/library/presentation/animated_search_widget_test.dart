import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/app/widgets/ink_filter_bar.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(
  TextEditingController controller, {
  double scale = 1,
  bool reduced = false,
  ValueChanged<String>? onChanged,
  VoidCallback? onClear,
}) => MaterialApp(
  theme: InkoraTheme.forest(),
  home: MediaQuery(
    data: MediaQueryData(
      textScaler: TextScaler.linear(scale),
      disableAnimations: reduced,
    ),
    child: Scaffold(
      appBar: AppBar(
        actions: [
          InkSearchField(
            controller: controller,
            hint: 'Search',
            onChanged: onChanged ?? (_) {},
            onClear: onClear ?? controller.clear,
          ),
        ],
      ),
      body: const SizedBox.expand(),
    ),
  ),
);

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('search line is centered at scale $scale', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_app(controller, scale: scale));
      await tester.tap(find.byKey(const Key('open-search')));
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      final center = tester.getCenter(field).dy;
      final hint = tester.getRect(find.text('Search'));
      expect(hint.center.dy, closeTo(center, 1));
      await tester.enterText(field, 'Atlas');
      await tester.pump();
      final editable = tester
          .state<EditableTextState>(find.byType(EditableText))
          .renderEditable;
      final line = editable.getLocalRectForCaret(const TextPosition(offset: 0));
      expect(editable.localToGlobal(line.center).dy, closeTo(center, 2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('overlay sits over the header band without moving it', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(controller));
    final trigger = tester.getRect(find.byKey(const Key('open-search')));
    final appBar = tester.getRect(find.byType(AppBar));
    await tester.tap(find.byKey(const Key('open-search')));
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byKey(const Key('search-overlay')));
    expect(bar.center.dy, closeTo(trigger.center.dy, 1));
    // Anchored at the trailing icon, inside the screen gutter.
    expect(bar.right, greaterThan(trigger.center.dx));
    expect(bar.right, lessThanOrEqualTo(800 - 12));
    expect(bar.width, lessThanOrEqualTo(640));
    expect(tester.getRect(find.byType(AppBar)), appBar);
    expect(tester.getRect(find.byKey(const Key('open-search'))), trigger);
    expect(find.byKey(const Key('open-search')).hitTestable(), findsNothing);
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'search opens, focuses and closes with reduced motion $reduced',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        final queries = <String>[];
        await tester.pumpWidget(
          _app(
            controller,
            reduced: reduced,
            onChanged: queries.add,
            onClear: () {
              controller.clear();
              queries.add('');
            },
          ),
        );
        expect(find.byType(TextField), findsNothing);
        await tester.tap(find.byKey(const Key('open-search')));
        await tester.pumpAndSettle();
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.focusNode!.hasFocus, true);
        expect(tester.testTextInput.isVisible, true);
        await tester.enterText(find.byType(TextField), 'Atlas');
        expect(queries, ['Atlas']);
        final clearBounds = tester.getRect(find.byTooltip('Clear search'));
        expect(clearBounds.height, greaterThanOrEqualTo(48));
        await tester.tap(find.byTooltip('Clear search'));
        await tester.pumpAndSettle();
        expect(controller.text, isEmpty);
        expect(queries, ['Atlas', '']);
        expect(find.byType(TextField), findsNothing);
        expect(tester.testTextInput.isVisible, false);
      },
    );
  }

  testWidgets('system Back closes the overlay and clears the query first', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(controller));
    await tester.tap(find.byKey(const Key('open-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Atlas');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(controller.text, isEmpty);
    expect(find.byType(Scaffold), findsOneWidget);
  });
}
