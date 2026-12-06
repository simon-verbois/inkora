import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/widgets/image_enhancement.dart';
import 'package:inkora/core/images/image_enhancement.dart';
import 'package:inkora/reader/domain/content_key.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_curl_texture_cache.dart';
import 'package:inkora/reader/presentation/reader_image_effects.dart';
import 'package:inkora/reader/presentation/reader_page_curl.dart';
import 'package:inkora/reader/presentation/reader_page_fold.dart';
import 'package:material_ui/material_ui.dart';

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

  testWidgets('the released corner carries signed motion and lands flat', (
    tester,
  ) async {
    const size = Size(240, 240);
    const bounds = Rect.fromLTWH(0, 0, 240, 240);
    const grab = Offset(240, 120);
    const duration = Duration(milliseconds: 250);
    final curl = ReaderPageCurl(
      from: [await solidPage(tester, Colors.red, bounds)],
      to: [await solidPage(tester, Colors.green, bounds)],
      target: 1,
      size: size,
      background: Colors.black,
      sign: 1,
      grabY: grab.dy,
      twoPages: false,
    );
    addTearDown(curl.dispose);
    for (final sign in [-1, 1]) {
      curl.dragY = sign * 10.0;
      curl.release(.35, sign * 160.0, duration);
      final atRelease = curl.fold(.35).project(grab);
      expect(atRelease.dy, closeTo(grab.dy + curl.dragY, .001));
      final early = curl
          .fold(.42, elapsed: const Duration(milliseconds: 50))
          .project(grab);
      expect((early.dy - atRelease.dy) * sign, greaterThan(0));
      final late = curl
          .fold(.94, elapsed: const Duration(milliseconds: 240))
          .project(grab);
      expect(late.dy, closeTo(grab.dy, .12));
      expect(curl.fold(1, elapsed: duration).normal.dy, 0);
      expect(curl.fold(0, elapsed: duration).normal.dy, 0);
    }
    curl.dragY = 0;
    curl.release(.35, 100000, duration);
    final peak = curl
        .fold(.55, elapsed: const Duration(milliseconds: 83))
        .project(grab);
    expect(peak.dy, closeTo(grab.dy + size.height * .08, .05));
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
    expect(pixel(110, 50).b, lessThan(pixel(70, 50).b));
    expect(pixel(110, 50).b, greaterThan(pixel(110, 50).g));
    expect(pixel(160, 50), Color(Colors.green.toARGB32()));

    // The verso covers the binding as the leaf comes down. A separately
    // interpolated verso can briefly expose the old (yellow) print here.
    final late = await renderCurl(tester, curl, .95);
    expect(late(99, 50).b, greaterThan(.8));
    expect(late(99, 50).r, lessThan(.16));
  });
  testWidgets('the cast shadow crosses artwork margins in both directions', (
    tester,
  ) async {
    const size = Size(250, 160);
    const bounds = Rect.fromLTWH(25, 20, 200, 120);
    const background = Color(0xFFCECED8);
    for (final sign in [-1.0, 1.0]) {
      final curl = ReaderPageCurl(
        from: [await solidPage(tester, Colors.red, bounds)],
        to: [await solidPage(tester, Colors.white, bounds)],
        target: 1,
        size: size,
        background: background,
        sign: sign,
        grabY: bounds.bottom,
        twoPages: false,
      )..dragY = -25;
      addTearDown(curl.dispose);
      final frame = await renderCurl(tester, curl, .28);
      final outerX = sign > 0 ? 230 : 20;
      expect(frame(outerX, 100), background);
      expect(frame(210, 145), background);
      final shadowOverMargin = [for (var x = 25; x < 225; x++) frame(x, 154)];
      expect(
        shadowOverMargin.any((color) => color.g < background.g - .04),
        isTrue,
      );
      final greens = [for (var x = 25; x < 225; x++) frame(x, 100).g];
      expect(greens, contains(1.0));
      expect(greens.any((green) => green > .72 && green < .98), isTrue);
    }
  });

  testWidgets('fold and underlay keep the resting raster effects', (
    tester,
  ) async {
    const size = Size(200, 100);
    final bounds = Offset.zero & size;
    const level = ImageEnhancement.strong;
    final program = (await tester.runAsync(
      () =>
          ui.FragmentProgram.fromAsset('assets/shaders/image_enhancement.frag'),
    ))!;
    final transform = visualColorTransform(
      VisualFilter.grayscale,
      deepenBlacks: true,
    )!;
    final filter = transform.filter;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawPaint(Paint()..color = const Color(0xFF242424));
    for (final (x, grey) in [80, 110, 125, 155, 170, 180, 200, 204].indexed) {
      final paint = Paint()..color = Color.fromARGB(255, grey, grey, grey);
      canvas.drawRect(Rect.fromLTWH(12 + x.toDouble(), 0, 1, 100), paint);
      canvas.drawRect(Rect.fromLTWH(172 + x.toDouble(), 0, 1, 100), paint);
    }
    final picture = recorder.endRecording();
    final image = (await tester.runAsync(() => picture.toImage(200, 100)))!;
    picture.dispose();
    addTearDown(image.dispose);
    final raw = RawImage(
      image: image,
      width: 200,
      height: 100,
      fit: BoxFit.fill,
    );

    Future<Color Function(int, int)> resting(ImageEnhancement strength) =>
        renderPixels(
          tester,
          ImageEnhancementScope(
            level: strength,
            program: program,
            child: EnhancedRawImage(raw: raw, colorTransform: transform),
          ),
        );

    final restingFrame = await resting(level);
    final unsharpened = await renderPixels(
      tester,
      ImageEnhancementScope(
        level: ImageEnhancement.off,
        child: ReaderFilteredImage(raw: raw, filter: filter),
      ),
    );
    expect([
      for (var x = 12; x < 20; x++) restingFrame(x, 50),
    ], isNot([for (var x = 12; x < 20; x++) unsharpened(x, 50)]));
    ReaderCurlPage page() => ReaderCurlPage(
      raw,
      bounds,
      bounds,
      transform,
      enhancement: program,
      strength: level.strength,
    );
    final curl = ReaderPageCurl(
      from: [page()],
      to: [page()],
      target: 1,
      size: size,
      background: Colors.white,
      sign: 1,
      grabY: 50,
      twoPages: false,
    );
    addTearDown(curl.dispose);
    final frame = await renderCurl(tester, curl, .32);
    for (final x in [
      10,
      for (var x = 12; x < 20; x++) x,
      50,
      160,
      for (var x = 172; x < 180; x++) x,
    ]) {
      expect(frame(x, 50), restingFrame(x, 50), reason: 'x=$x');
    }
    expect(
      frame(50, 50),
      Colors.black,
      reason: 'the moving artwork retains its corrected black point',
    );
  });

  testWidgets('curl sheets are sized to device pixels and reused', (
    tester,
  ) async {
    ReaderCurlTextureCache.clear();
    addTearDown(ReaderCurlTextureCache.clear);
    final key = ContentKey(
      accountId: 'account',
      bookId: 'book',
      revision: 'revision',
      pageIndex: 0,
    );
    final source = (await tester.runAsync(() => solidImage(800, 1200)))!;
    addTearDown(source.dispose);
    const bounds = Rect.fromLTWH(0, 0, 200, 300);
    ReaderCurlPage page() => ReaderCurlPage(
      RawImage(image: source, filterQuality: FilterQuality.low),
      bounds,
      bounds,
      visualColorTransform(VisualFilter.sepia),
      content: key,
      pixelRatio: 2,
    );

    final first = page();
    addTearDown(first.dispose);
    first.warm();
    final stored = ReaderCurlTextureCache.keys.single;
    expect(stored.width, 400, reason: 'device pixels, not source pixels');
    expect(stored.height, 600);
    final bytes = ReaderCurlTextureCache.bytes;

    final second = page();
    addTearDown(second.dispose);
    second.warm();
    expect(ReaderCurlTextureCache.keys, hasLength(1));
    expect(ReaderCurlTextureCache.bytes, bytes);
  });

  testWidgets('curl texture cache follows content invalidation', (
    tester,
  ) async {
    ReaderCurlTextureCache.clear();
    addTearDown(ReaderCurlTextureCache.clear);
    final key = ContentKey(
      accountId: 'account',
      bookId: 'book',
      revision: 'revision',
      pageIndex: 0,
    );
    final textureKey = ReaderCurlTextureKey(
      content: key,
      sourceWidth: 16,
      sourceHeight: 16,
      sampling: FilterQuality.low,
      filter: null,
      invertColors: false,
      strength: 450,
      sourceVisible: const Rect.fromLTWH(0, 0, 16, 16),
      width: 16,
      height: 16,
    );
    final image = (await tester.runAsync(() => solidImage(16, 16)))!;
    ReaderCurlTextureCache.store(textureKey, image);
    expect(ReaderCurlTextureCache.acquire(textureKey), same(image));
    ReaderCurlTextureCache.invalidate(key);
    expect(ReaderCurlTextureCache.acquire(textureKey), isNull);
  });

  testWidgets('curl texture cache never evicts the sheet it just stored', (
    tester,
  ) async {
    ReaderCurlTextureCache.clear();
    addTearDown(ReaderCurlTextureCache.clear);
    const bytes = 2048 * 2048 * 4;
    ReaderCurlTextureKey key(int page) => ReaderCurlTextureKey(
      content: ContentKey(
        accountId: 'account',
        bookId: 'book',
        revision: 'revision',
        pageIndex: page,
      ),
      sourceWidth: 2048,
      sourceHeight: 2048,
      sampling: FilterQuality.low,
      filter: null,
      invertColors: false,
      strength: 0,
      sourceVisible: const Rect.fromLTWH(0, 0, 2048, 2048),
      width: 2048,
      height: 2048,
    );
    final first = (await tester.runAsync(() => solidImage(2048, 2048)))!;
    final neighbor = (await tester.runAsync(() => solidImage(2048, 2048)))!;
    final refreshed = (await tester.runAsync(() => solidImage(2048, 2048)))!;

    ReaderCurlTextureCache.store(key(0), first);
    // Acquiring keeps the cache's ownership, so bytes must not drift.
    expect(ReaderCurlTextureCache.acquire(key(0)), same(first));
    expect(ReaderCurlTextureCache.acquire(key(0)), same(first));
    expect(ReaderCurlTextureCache.bytes, bytes);
    ReaderCurlTextureCache.store(key(1), neighbor);
    ReaderCurlTextureCache.store(key(0), refreshed);
    // A stale LRU entry used to evict and dispose the sheet during its own
    // store call, so the caller cloned an already disposed image.
    final handle = refreshed.clone();
    expect(handle.width, 2048);
    handle.dispose();
    expect(
      ReaderCurlTextureCache.keys.toSet().length,
      ReaderCurlTextureCache.keys.length,
    );
    expect(
      ReaderCurlTextureCache.bytes,
      lessThanOrEqualTo(ReaderCurlTextureCache.maximumBytes),
    );
  });
}

Future<ui.Image> solidImage(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawPaint(Paint()..color = Colors.red);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  return image;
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
  final motion = AnimationController(vsync: tester, value: progress);
  addTearDown(motion.dispose);
  return renderPixels(
    tester,
    CustomPaint(
      size: curl.size,
      painter: ReaderPageCurlPainter(motion, () => curl),
    ),
  );
}

Future<Color Function(int, int)> renderPixels(
  WidgetTester tester,
  Widget child,
) async {
  const key = Key('curl-pixels');
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RepaintBoundary(key: key, child: child),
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
