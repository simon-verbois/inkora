import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/widgets/route_visibility.dart';
import 'package:material_ui/material_ui.dart';

class _Probe extends StatefulWidget {
  const _Probe(this.changes);
  final List<bool> changes;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with RouteVisibilityMixin<_Probe> {
  @override
  void routeVisibilityChanged(bool visible) => widget.changes.add(visible);
  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

void main() {
  late List<bool> changes;
  late GlobalKey<NavigatorState> navigator;
  setUp(() {
    changes = [];
    navigator = GlobalKey<NavigatorState>();
  });

  _ProbeState probe(WidgetTester tester) =>
      tester.state<_ProbeState>(find.byType(_Probe, skipOffstage: false));

  Future<void> mount(WidgetTester tester, {bool tickers = true}) =>
      tester.pumpWidget(
        TickerMode(
          enabled: tickers,
          child: MaterialApp(navigatorKey: navigator, home: _Probe(changes)),
        ),
      );

  testWidgets('a covering page hides the route only once it has opened', (
    tester,
  ) async {
    await mount(tester);
    expect(probe(tester).routeVisible, isTrue);
    expect(changes, isEmpty);
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(changes, isEmpty, reason: 'mid-transition stays visible');
    await tester.pumpAndSettle();
    expect(probe(tester).routeVisible, isFalse);
    expect(changes, [false]);
    navigator.currentState!.pop();
    await tester.pump();
    expect(changes, [false, true], reason: 'visible as soon as Back starts');
    await tester.pumpAndSettle();
    expect(changes, [false, true]);
  });

  testWidgets('dialogs and sheets keep the page visible', (tester) async {
    await mount(tester);
    unawaited(
      showDialog<void>(
        context: navigator.currentContext!,
        builder: (_) => const AlertDialog(content: Text('Dialog')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Dialog'), findsOneWidget);
    expect(probe(tester).routeVisible, isTrue);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    unawaited(
      showModalBottomSheet<void>(
        context: navigator.currentContext!,
        builder: (_) => const Text('Sheet'),
      ),
    );
    await tester.pumpAndSettle();
    expect(probe(tester).routeVisible, isTrue);
    expect(changes, isEmpty);
  });

  testWidgets('a page covering an enclosing route also hides nested pages', (
    tester,
  ) async {
    final nested = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: Navigator(
          key: nested,
          onGenerateRoute: (_) =>
              MaterialPageRoute<void>(builder: (_) => _Probe(changes)),
        ),
      ),
    );
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      ),
    );
    await tester.pumpAndSettle();
    expect(changes, [false]);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(changes, [false, true]);
  });

  testWidgets('disabled tickers hide a page mounted offstage once', (
    tester,
  ) async {
    await mount(tester, tickers: false);
    expect(probe(tester).routeVisible, isFalse);
    expect(changes, [false]);
    await mount(tester);
    expect(probe(tester).routeVisible, isTrue);
    expect(changes, [false, true]);
  });

  testWidgets('disposed pages stop listening to the covering route', (
    tester,
  ) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: ValueListenableBuilder(
          valueListenable: shown,
          builder: (_, visible, _) =>
              visible ? _Probe(changes) : const SizedBox(),
        ),
      ),
    );
    shown.value = false;
    await tester.pump();
    expect(find.byType(_Probe), findsNothing);
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      ),
    );
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
