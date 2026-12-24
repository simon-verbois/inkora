import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/widgets/stale_keyboard_guard.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  double? seen;
  Widget app({bool field = false, FocusNode? focus}) => MaterialApp(
    home: StaleKeyboardGuard(
      child: Builder(
        builder: (context) {
          seen = MediaQuery.viewInsetsOf(context).bottom;
          return Scaffold(
            body: field ? TextField(focusNode: focus) : const SizedBox(),
          );
        },
      ),
    ),
  );

  void keyboard(WidgetTester tester, double height) {
    tester.view.viewInsets = FakeViewPadding(bottom: height);
    addTearDown(tester.view.resetViewInsets);
  }

  testWidgets(
    'a keyboard inset with no focused field is dropped after the grace',
    (tester) async {
      keyboard(tester, 300);
      await tester.pumpWidget(app());
      expect(seen, greaterThan(0));
      await tester.pump(const Duration(milliseconds: 700));
      expect(seen, 0);
      tester.view.resetViewInsets();
      await tester.pump();
      expect(seen, 0);
      keyboard(tester, 250);
      await tester.pump();
      expect(seen, greaterThan(0));
    },
  );

  testWidgets('a focused text field keeps the keyboard inset', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    keyboard(tester, 300);
    await tester.pumpWidget(app(field: true, focus: focus));
    focus.requestFocus();
    await tester.pump(const Duration(seconds: 2));
    expect(seen, greaterThan(0));
    focus.unfocus();
    await tester.pump(const Duration(milliseconds: 700));
    expect(seen, 0);
  });
}
