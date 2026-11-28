import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/presentation/reader_page_curl.dart';
import 'package:inkora/reader/presentation/reader_page_fold.dart';

void main() {
  test('the grabbed edge tracks both axes and the binding stays fixed', () {
    const size = Size(200, 260);
    const grab = Offset(200, 100);
    final straight = ReaderPageFold(
      size: size,
      grabY: grab.dy,
      progress: .28,
      dragY: 0,
    );
    expect(straight.normal.dy, 0);
    for (final vertical in [-32.0, 38.0]) {
      final fold = ReaderPageFold(
        size: size,
        grabY: grab.dy,
        progress: .28,
        dragY: vertical,
      );
      final corner = fold.project(grab);
      expect(corner.dx, closeTo(88, .001));
      expect(corner.dy, closeTo(grab.dy + vertical, .001));
      expect(fold.project(Offset.zero), Offset.zero);
      expect(fold.project(const Offset(0, 260)), const Offset(0, 260));
      expect(fold.perspective(grab), corner);
      expect(fold.perspective(Offset.zero), Offset.zero);
      expect(fold.perspective(const Offset(0, 260)), const Offset(0, 260));
      expect(fold.depth(grab), greaterThan(0));
      const liftedEdge = Offset(200, 125);
      expect(fold.perspective(liftedEdge), isNot(fold.project(liftedEdge)));
      expect(fold.triangles(back: true).length, inInclusiveRange(3, 156));
    }
  });

  testWidgets('a single sheet exposes the incoming page while it is held', (
    tester,
  ) async {
    const size = Size(200, 100);
    const bounds = Rect.fromLTWH(0, 0, 200, 100);
    final curl = ReaderPageCurl(
      from: [await solidPage(tester, Colors.red, bounds)],
      to: [await solidPage(tester, Colors.green, bounds)],
      target: 1,
      size: size,
      background: Colors.black,
      sign: 1,
      grabY: 50,
      twoPages: false,
    );
    addTearDown(curl.dispose);
    final frame = await renderCurl(tester, curl, .32);
    expect(frame(180, 50), Color(Colors.green.toARGB32()));
    final shaded = frame(133, 50);
    expect(shaded.g, lessThan(frame(180, 50).g));
    expect(shaded.g, greaterThan(shaded.r));
    expect(frame(10, 50), Color(Colors.red.toARGB32()));
  });

  testWidgets('the fold reveals incoming recto and verso on a double spread', (
    tester,
  ) async {
    const size = Size(200, 100);
    const left = Rect.fromLTWH(0, 0, 100, 100);
    const right = Rect.fromLTWH(100, 0, 100, 100);
    final curl = ReaderPageCurl(
      from: [
        await solidPage(tester, Colors.yellow, left),
        await solidPage(tester, Colors.red, right),
      ],
      to: [
        await solidPage(tester, Colors.blue, left),
        await solidPage(tester, Colors.green, right),
      ],
      target: 1,
      size: size,
      background: Colors.black,
      sign: 1,
      grabY: 50,
      twoPages: true,
    );
    addTearDown(curl.dispose);
    final pixel = await renderCurl(tester, curl, .85);

    expect(pixel(20, 50), Color(Colors.yellow.toARGB32()));
    expect(pixel(70, 50), Color(Colors.blue.toARGB32()));
    expect(pixel(160, 50), Color(Colors.green.toARGB32()));
  });
}

Future<ReaderCurlPage> solidPage(
  WidgetTester tester,
  Color color,
  Rect bounds,
) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawPaint(Paint()..color = color);
  final picture = recorder.endRecording();
  final image = (await tester.runAsync(() => picture.toImage(16, 16)))!;
  picture.dispose();
  addTearDown(image.dispose);
  return ReaderCurlPage(RawImage(image: image), bounds, bounds, null);
}

Future<Color Function(int, int)> renderCurl(
  WidgetTester tester,
  ReaderPageCurl curl,
  double progress,
) async {
  const key = Key('curl-pixels');
  await tester.pumpWidget(
    Center(
      child: RepaintBoundary(
        key: key,
        child: CustomPaint(
          size: curl.size,
          painter: ReaderPageCurlPainter(
            AlwaysStoppedAnimation(progress),
            () => curl,
          ),
        ),
      ),
    ),
  );
  final frame = await tester
      .renderObject<RenderRepaintBoundary>(find.byKey(key))
      .toImage();
  final width = frame.width;
  final data = (await tester.runAsync(
    () => frame.toByteData(format: ui.ImageByteFormat.rawRgba),
  ))!;
  frame.dispose();
  await tester.pumpWidget(const SizedBox.shrink());
  return (int x, int y) {
    final index = (y * width + x) * 4;
    return Color.fromARGB(
      data.getUint8(index + 3),
      data.getUint8(index),
      data.getUint8(index + 1),
      data.getUint8(index + 2),
    );
  };
}
