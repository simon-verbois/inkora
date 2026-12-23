import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/inkora_page.dart';
import 'package:inkora/app/theme/inkora_motion.dart';
import 'package:inkora/app/theme/inkora_page_transitions.dart';
import 'package:material_ui/material_ui.dart';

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

  // The route's own fade is the FadeTransition around the page.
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

  Future<Object?> backEvent(WidgetTester tester, String method) async {
    final channel = SystemChannels.backGesture;
    final response = await tester.binding.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(
            MethodCall(method, {
              'touchOffset': [0.0, 300.0],
              'progress': method == 'updateBackGestureProgress' ? .5 : 0.0,
              'swipeEdge': 0,
            }),
          ),
          null,
        );
    return response == null ? null : channel.codec.decodeEnvelope(response);
  }

  testWidgets('the back gesture has no preview: the page never moves', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(app(navigator));
    final home = find.byKey(const Key('home'));
    final home0 = tester.getRect(home);
    unawaited(navigator.currentState!.push(next()));
    await tester.pumpAndSettle();
    final page = find.byKey(const Key('next'));
    final rect = tester.getRect(page);

    // A cancelled swipe changes nothing at any moment.
    expect(await backEvent(tester, 'startBackGesture'), isTrue);
    for (final progress in [.2, .5, .8]) {
      await tester.pump();
      expect(tester.getRect(page), rect);
      expect(opacityOf(tester, page), 1, reason: 'dragging at $progress');
      await backEvent(tester, 'updateBackGestureProgress');
    }
    expect(tester.getRect(home), home0, reason: 'covered page stays still');
    await backEvent(tester, 'cancelBackGesture');
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getRect(page), rect);
      expect(opacityOf(tester, page), 1, reason: 'cancel frame $i');
    }
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);

    // A committed swipe only fades the page out, in place.
    expect(await backEvent(tester, 'startBackGesture'), isTrue);
    await backEvent(tester, 'updateBackGestureProgress');
    await tester.pump();
    expect(opacityOf(tester, page), 1);
    await backEvent(tester, 'commitBackGesture');
    var previous = 1.0;
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (page.evaluate().isEmpty) break;
      expect(tester.getRect(page), rect, reason: 'commit frame $i');
      expect(tester.getRect(home), home0);
      final opacity = opacityOf(tester, page);
      expect(opacity, lessThanOrEqualTo(previous));
      previous = opacity;
    }
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    expect(home, findsOneWidget);
  });

  testWidgets('raster reader slides in while the covered page stays fixed', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(app(navigator));
    final context = navigator.currentContext!;
    const key = Key('raster-reader');
    const page = InkoraPage<void>(slide: true, child: Scaffold(key: key));
    unawaited(navigator.currentState!.push(page.createRoute(context)));
    await tester.pump();
    await tester.pump(InkoraMotion.route ~/ 2);
    expect(tester.getTopLeft(find.byKey(const Key('home'))), Offset.zero);
    final reader = find.byKey(key);
    expect(tester.getTopLeft(reader).dx, 400);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(reader), Offset.zero);
  });

  test('routes use the reference duration in both directions', () {
    expect(InkoraMotion.route, const Duration(milliseconds: 240));
    expect(InkoraMotion.routeReverse, InkoraMotion.route);
    const builder = InkoraPageTransitionsBuilder();
    expect(builder.transitionDuration, InkoraMotion.route);
    expect(builder.reverseTransitionDuration, InkoraMotion.routeReverse);
    expect(builder.delegatedTransition, isNull);
  });
}
