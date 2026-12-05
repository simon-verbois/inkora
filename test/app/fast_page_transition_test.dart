import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/theme/inkora_motion.dart';
import 'package:inkora/app/theme/inkora_page_transitions.dart';

void main() {
  Widget app(GlobalKey<NavigatorState> navigator) => MaterialApp(
    navigatorKey: navigator,
    theme: ThemeData(
      platform: TargetPlatform.android,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {TargetPlatform.android: InkoraPageTransitionsBuilder()},
      ),
    ),
    home: const Scaffold(key: Key('home'), body: Text('home')),
  );

  Route<void> next() => MaterialPageRoute<void>(
    builder: (_) => const Scaffold(key: Key('next'), body: Text('next')),
  );

  // The route's own fade is the outermost FadeTransition around the page; the
  // SDK's resting fade inside it stays at 1.
  double opacityOf(WidgetTester tester, Finder page) => tester
      .widgetList<FadeTransition>(
        find.ancestor(of: page, matching: find.byType(FadeTransition)),
      )
      .map((fade) => fade.opacity.value)
      .reduce((a, b) => a < b ? a : b);

  testWidgets('a push only fades: no horizontal travel for either page', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(app(navigator));
    final home = find.byKey(const Key('home'));
    final home0 = tester.getTopLeft(home);
    unawaited(navigator.currentState!.push(next()));
    await tester.pump();
    final page = find.byKey(const Key('next'));
    var previous = -1.0;
    double? firstOpacity;
    for (var elapsed = 0; elapsed < 120; elapsed += 20) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.getTopLeft(page), Offset.zero, reason: '$elapsed ms');
      expect(
        tester.getTopLeft(home),
        home0,
        reason: 'covered page stays still',
      );
      final opacity = opacityOf(tester, page);
      expect(opacity, greaterThanOrEqualTo(previous));
      firstOpacity ??= opacity;
      previous = opacity;
    }
    expect(previous, greaterThan(0));
    expect(firstOpacity, lessThan(1), reason: 'the page fades in');
    await tester.pumpAndSettle();
    expect(opacityOf(tester, page), 1);
    expect(find.byKey(const Key('home')), findsNothing);
  });

  testWidgets('a pop fades out within the reverse duration', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(app(navigator));
    unawaited(navigator.currentState!.push(next()));
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(InkoraMotion.routeReverse ~/ 2);
    final page = find.byKey(const Key('next'));
    expect(tester.getTopLeft(page), Offset.zero);
    expect(opacityOf(tester, page), inExclusiveRange(0, 1));
    await tester.pump(InkoraMotion.routeReverse);
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    expect(find.byKey(const Key('home')), findsOneWidget);
  });

  test('route durations are short enough to read as instant', () {
    expect(
      InkoraMotion.route,
      lessThanOrEqualTo(const Duration(milliseconds: 150)),
    );
    expect(InkoraMotion.routeReverse, lessThanOrEqualTo(InkoraMotion.route));
    const builder = InkoraPageTransitionsBuilder();
    expect(builder.transitionDuration, InkoraMotion.route);
    expect(builder.reverseTransitionDuration, InkoraMotion.routeReverse);
    expect(builder.delegatedTransition, isNull);
  });
}
