import 'dart:ui' show SemanticsRole;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/icons/inkora_icons.dart';
import 'package:inkora/app/widgets/ink_dropdown.dart';
import 'package:material_ui/material_ui.dart';

const _trigger = Key('dropdown');
final _menu = find.byWidgetPredicate(
  (widget) =>
      widget is Semantics && widget.properties.role == SemanticsRole.menu,
);
Finder _option(int value) => find.byKey(ValueKey(value));

Future<void> _mount(
  WidgetTester tester, {
  required Size size,
  required ValueChanged<int>? onChanged,
  bool reduceMotion = false,
  bool rtl = false,
  bool nearBottom = false,
  double textScale = 1,
  int selected = 12,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: reduceMotion,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: child!,
        ),
      ),
      home: Scaffold(
        body: Align(
          alignment: nearBottom ? Alignment.bottomCenter : Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: InkDropdown<int>(
              key: _trigger,
              value: selected,
              decoration: const InputDecoration(labelText: 'Mode'),
              items: [
                for (var value = 0; value < 18; value++)
                  InkDropdownOption(
                    key: ValueKey(value),
                    value: value,
                    child: Text(
                      value.isEven ? 'Choice number $value' : 'Option $value',
                    ),
                  ),
              ],
              onChanged: onChanged,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'wide dropdown fades in at a fixed size and scrolls to the selection',
    (tester) async {
      int? changed;
      await _mount(
        tester,
        size: const Size(1100, 700),
        onChanged: (value) => changed = value,
      );
      final trigger = tester.getRect(find.byKey(_trigger));
      await tester.tap(find.byKey(_trigger));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final opening = tester.getRect(_menu);
      final fade = tester.widget<FadeTransition>(
        find.ancestor(of: _menu, matching: find.byType(FadeTransition)).first,
      );
      expect(fade.opacity.value, allOf(greaterThan(0), lessThan(1)));
      await tester.pumpAndSettle();
      expect(tester.getRect(_menu), opening);
      expect(opening.left, trigger.left);
      expect(opening.top, greaterThan(trigger.bottom));
      expect(opening.width, lessThanOrEqualTo(360));
      expect(opening.height, lessThanOrEqualTo(360));
      expect(_option(12).hitTestable(), findsOneWidget);
      expect(
        find.descendant(of: _option(12), matching: find.byIcon(InkIcons.check)),
        findsOneWidget,
      );
      await tester.tap(_option(13));
      await tester.pumpAndSettle();
      expect(changed, 13);
      expect(_menu, findsNothing);
    },
  );

  testWidgets(
    'compact dropdown opens above a low RTL trigger with large text and reduced motion',
    (tester) async {
      await _mount(
        tester,
        size: const Size(320, 520),
        onChanged: (_) => fail('Dismissing must not change selection'),
        reduceMotion: true,
        rtl: true,
        nearBottom: true,
        textScale: 2,
      );
      final trigger = tester.getRect(find.byKey(_trigger));
      await tester.tap(find.byKey(_trigger));
      await tester.pump();
      final menu = tester.getRect(_menu);
      expect(menu.right, trigger.right);
      expect(menu.bottom, lessThan(trigger.top));
      expect(menu.left, greaterThanOrEqualTo(8));
      expect(_option(12).hitTestable(), findsOneWidget);
      expect(
        find.ancestor(of: _menu, matching: find.byType(FadeTransition)),
        findsNothing,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_menu, findsNothing);
      expect(find.byKey(_trigger).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'keyboard opens, moves selection and returns to the field on Escape',
    (tester) async {
      int? changed;
      await _mount(
        tester,
        size: const Size(400, 640),
        selected: 1,
        onChanged: (value) => changed = value,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_menu, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_menu, findsNothing);
      expect(changed, isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(changed, 2);
    },
  );
}
