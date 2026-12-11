import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/home_navigation.dart';
import '../support/ui_harness.dart';

void main() {
  backGestureTests();
  for (final page in ['Home', 'Settings']) {
    testWidgets(
      'Back closes the $page search overlay and the platform keeps asking the app',
      (tester) async {
        var exited = 0;
        final handlesBack = <Object?>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'SystemNavigator.pop') exited++;
            if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
              handlesBack.add(call.arguments);
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final harness = await UiHarness.create(tester);
        addTearDown(() => harness.close(tester));
        await harness.mount(tester);
        if (page == 'Settings') await openSettings(tester);
        final onSettings = find.byKey(const Key('settings-search-toggle'));
        final toggle = Key(
          page == 'Settings' ? 'settings-search-toggle' : 'open-search',
        );
        await tester.tap(find.byKey(toggle).hitTestable().last);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('search-overlay')), findsOneWidget);
        expect(handlesBack.last, true);
        // The keyboard hides the bottom bar and its Back handlers; the platform
        // must still be told that the app handles Back (the overlay is open).
        tester.view.viewInsets = const FakeViewPadding(bottom: 600);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        expect(handlesBack.last, true);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(handlesBack.last, true);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(exited, 0);
        expect(find.byKey(const Key('search-overlay')), findsNothing);
        // Settings is stacked over Home, so the app still handles Back there.
        expect(handlesBack.last, page == 'Settings');
        // Still on the same page, not sent back to Home.
        expect(onSettings.evaluate().isNotEmpty, page == 'Settings');
        await harness.close(tester);
      },
    );
  }
}

Future<void> _gesture(WidgetTester tester, String method) async {
  final channel = SystemChannels.backGesture;
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(
      MethodCall(method, {
        'touchOffset': [0.0, 300.0],
        'progress': method == 'updateBackGestureProgress' ? .4 : 0.0,
        'swipeEdge': 0,
      }),
    ),
    null,
  );
}

void backGestureTests() {
  testWidgets(
    'the Back gesture closes the Settings search overlay, not Settings',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final harness = await UiHarness.create(tester);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      await openSettings(tester);
      await tester.tap(
        find.byKey(const Key('settings-search-toggle')).hitTestable().last,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('search-overlay')), findsOneWidget);
      await _gesture(tester, 'startBackGesture');
      await _gesture(tester, 'updateBackGestureProgress');
      await tester.pump();
      await _gesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('search-overlay')), findsNothing);
      expect(find.byKey(const Key('settings-search-toggle')), findsOneWidget);
      await harness.close(tester);
    },
  );
}
