import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/presentation/reader_tap_detector.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<({List<int> taps, ScrollController scroll})> mount(
    WidgetTester tester,
  ) async {
    final taps = <int>[];
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderTapDetector(
          onTap: () => taps.add(taps.length),
          child: ListView.builder(
            controller: scroll,
            itemExtent: 200,
            itemCount: 200,
            itemBuilder: (_, i) => Text('page $i'),
          ),
        ),
      ),
    );
    return (taps: taps, scroll: scroll);
  }

  testWidgets('a quick still tap toggles once', (tester) async {
    final m = await mount(tester);
    await tester.tapAt(const Offset(200, 300));
    await tester.pump();
    expect(m.taps, hasLength(1));
  });

  testWidgets('a short slow slide is not a tap', (tester) async {
    final m = await mount(tester);
    final gesture = await tester.startGesture(const Offset(200, 300));
    await gesture.moveBy(const Offset(0, -6));
    await gesture.moveBy(
      const Offset(0, -6),
    ); // 12 px: past 8 px, below the 18 px arena slop
    await gesture.up();
    await tester.pumpAndSettle();
    expect(m.taps, isEmpty);
  });

  testWidgets('a long press is not a tap', (tester) async {
    final m = await mount(tester);
    final gesture = await tester.startGesture(const Offset(200, 300));
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.up(timeStamp: const Duration(milliseconds: 400));
    await tester.pump();
    expect(m.taps, isEmpty);
  });

  testWidgets('a second finger cancels the tap', (tester) async {
    final m = await mount(tester);
    final first = await tester.startGesture(const Offset(100, 300));
    final second = await tester.startGesture(const Offset(300, 300));
    await first.up();
    await second.up();
    await tester.pump();
    expect(m.taps, isEmpty);
  });

  testWidgets('a real scroll never toggles', (tester) async {
    final m = await mount(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(m.scroll.offset, greaterThan(0));
    expect(m.taps, isEmpty);
  });

  testWidgets('the touch that stops a fling does not toggle', (tester) async {
    final m = await mount(tester);
    await tester.fling(find.byType(ListView), const Offset(0, -300), 3000);
    await tester.pump(const Duration(milliseconds: 100));
    final moving = m.scroll.offset;
    await tester.pump(const Duration(milliseconds: 50));
    expect(m.scroll.offset, greaterThan(moving), reason: 'still coasting');
    // Touch down to stop it, then lift without moving: a "tap".
    await tester.tapAt(const Offset(200, 300));
    await tester.pump();
    expect(m.taps, isEmpty, reason: 'it only stopped the scroll');
    final stopped = m.scroll.offset;
    await tester.pump(const Duration(seconds: 1));
    expect(m.scroll.offset, stopped, reason: 'the fling was stopped');
    // At rest, the next tap is deliberate.
    await tester.tapAt(const Offset(200, 300));
    await tester.pump();
    expect(m.taps, hasLength(1));
  });
}
