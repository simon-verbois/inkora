import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/widgets/image_enhancement.dart';
import 'package:inkora/core/images/image_enhancement.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_image_effects.dart';
import 'package:inkora/reader/presentation/reader_page_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/reader_fakes.dart';
import '../../support/reader_widget_support.dart';

void main() {
  testWidgets(
    'enabled strength changes soft-edge pixels without changing source samples',
    (tester) async {
      final program = await tester.runAsync(
        () => ui.FragmentProgram.fromAsset(
          'assets/shaders/image_enhancement.frag',
        ),
      );
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 8, 8),
        Paint()..color = const Color(0xFFCCCCCC),
      );
      for (final (x, gray) in [80, 110, 125, 155, 170, 180, 200, 204].indexed) {
        canvas.drawRect(
          Rect.fromLTWH(x.toDouble(), 0, 1, 8),
          Paint()..color = Color.fromARGB(255, gray, gray, gray),
        );
      }
      final picture = recorder.endRecording();
      final image = (await tester.runAsync(() => picture.toImage(8, 8)))!;
      picture.dispose();
      addTearDown(image.dispose);
      final captures = <List<int>>[];
      const key = Key('soft-edge');
      for (final (level, sampling) in [
        (ImageEnhancement.gentle, FilterQuality.low),
        (ImageEnhancement.strong, FilterQuality.low),
        (ImageEnhancement.strong, FilterQuality.none),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: RepaintBoundary(
                key: key,
                child: ImageEnhancementScope(
                  level: level,
                  program: program,
                  child: EnhancedRawImage(
                    raw: RawImage(
                      image: image,
                      width: 128,
                      height: 128,
                      fit: BoxFit.fill,
                      filterQuality: sampling,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final snapshot = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(key))
            .toImage();
        final data = (await tester.runAsync(() => snapshot.toByteData()))!;
        captures.add([
          for (var x = 0; x < 128; x++) data.getUint8((64 * 128 + x) * 4),
        ]);
        snapshot.dispose();
        expect(
          tester
              .widget<EnhancedRawImage>(find.byType(EnhancedRawImage))
              .raw
              .image,
          same(image),
        );
      }
      expect(captures[0], isNot(equals(captures[1])));
      expect(
        captures[1],
        isNot(equals(captures[2])),
        reason: 'Changing only sampling must repaint the retained shader',
      );
      expect(
        captures.expand((row) => row),
        everyElement(inInclusiveRange(79, 205)),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'strength changes borrow the same decoded page without reacquisition',
    (tester) async {
      final program = await tester.runAsync(
        () => ui.FragmentProgram.fromAsset(
          'assets/shaders/image_enhancement.frag',
        ),
      );
      final source = FixturePageSource();
      final manifest = readerManifest(count: 1);
      ui.Image? decoded;
      Object? provider;
      for (final level in [...ImageEnhancement.values, ImageEnhancement.off]) {
        await tester.pumpWidget(
          MaterialApp(
            home: ImageEnhancementScope(
              level: level,
              program: program,
              child: SizedBox(
                width: 100,
                height: 150,
                child: ReaderPageImage(
                  manifest: manifest,
                  index: 0,
                  source: source,
                ),
              ),
            ),
          ),
        );
        await settleReaderImages(tester);
        final image = tester.widget<Image>(find.byType(Image));
        final enhanced = tester.widget<EnhancedRawImage>(
          find.byType(EnhancedRawImage),
        );
        decoded ??= enhanced.raw.image;
        provider ??= image.image;
        expect(enhanced.raw.image, same(decoded));
        expect(image.image, provider);
        expect(source.requests, hasLength(1));
        expect(find.byType(ImageFiltered), findsNothing);
        if (level == ImageEnhancement.off) {
          expect(find.byType(RawImage), findsOneWidget);
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'shader preserves image geometry, transparent alpha and flat colors',
    (tester) async {
      final program = await tester.runAsync(
        () => ui.FragmentProgram.fromAsset(
          'assets/shaders/image_enhancement.frag',
        ),
      );
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 16, 16),
        Paint()..color = const Color(0xFF336699),
      );
      canvas.drawRect(
        const Rect.fromLTWH(16, 0, 16, 16),
        Paint()..color = const Color(0x80336699),
      );
      final picture = recorder.endRecording();
      final image = (await tester.runAsync(() => picture.toImage(32, 32)))!;
      picture.dispose();
      addTearDown(image.dispose);
      const key = Key('enhancement-pixels');
      for (final (fit, filter, deepenBlacks, expectedRgb) in [
        (BoxFit.fill, VisualFilter.original, false, [51, 102, 153]),
        (BoxFit.contain, VisualFilter.grayscale, false, [95, 95, 95]),
        (BoxFit.cover, VisualFilter.original, false, [51, 102, 153]),
        (BoxFit.contain, VisualFilter.grayscale, true, [69, 69, 69]),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: RepaintBoundary(
                key: key,
                child: ImageEnhancementScope(
                  level: ImageEnhancement.strong,
                  program: program,
                  child: EnhancedRawImage(
                    colorTransform: visualColorTransform(
                      filter,
                      deepenBlacks: deepenBlacks,
                    ),
                    raw: RawImage(
                      image: image,
                      width: 128,
                      height: 128,
                      fit: fit,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.getSize(find.byKey(key)), const Size(128, 128));
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(key),
        );
        final snapshot = await boundary.toImage();
        final data = (await tester.runAsync(
          () => snapshot.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
        ))!;
        for (final (x, y, alpha) in [
          (16, 16, 255),
          (100, 16, 128),
          (16, 100, 0),
        ]) {
          final offset = (y * snapshot.width + x) * 4;
          expect(data.getUint8(offset + 3), closeTo(alpha, 1));
          if (alpha != 0) {
            for (final (channel, expected) in expectedRgb.indexed) {
              expect(data.getUint8(offset + channel), closeTo(expected, 2));
            }
          }
        }
        snapshot.dispose();
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'shader colour transforms match the former paint-time ColorFilter',
    (tester) async {
      final program = (await tester.runAsync(
        () => ui.FragmentProgram.fromAsset(
          'assets/shaders/image_enhancement.frag',
        ),
      ))!;
      // Gradients in every channel plus an alpha ramp exercise the clamp,
      // offset and premultiplication paths of each matrix.
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      for (var x = 0; x < 32; x++) {
        for (var y = 0; y < 32; y++) {
          canvas.drawRect(
            Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
            Paint()
              ..color = Color.fromARGB(
                y < 28 ? 255 : 40 + x * 6,
                (x * 8).clamp(0, 255),
                (y * 8).clamp(0, 255),
                255 - x * 8,
              ),
          );
        }
      }
      final picture = recorder.endRecording();
      final image = (await tester.runAsync(() => picture.toImage(32, 32)))!;
      picture.dispose();
      addTearDown(image.dispose);

      Future<ByteData> capture(Widget child) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: RepaintBoundary(
                key: const Key('transform-parity'),
                child: ImageEnhancementScope(
                  level: ImageEnhancement.balanced,
                  program: program,
                  child: child,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final snapshot = await tester
            .renderObject<RenderRepaintBoundary>(
              find.byKey(const Key('transform-parity')),
            )
            .toImage();
        final data = (await tester.runAsync(
          () => snapshot.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
        ))!;
        snapshot.dispose();
        return data;
      }

      final raw = RawImage(
        image: image,
        width: 32,
        height: 32,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.low,
      );
      var compared = 0;
      for (final filter in VisualFilter.values) {
        for (final deepenBlacks in [false, true]) {
          final transform = visualColorTransform(
            filter,
            deepenBlacks: deepenBlacks,
          );
          if (transform == null) continue;
          final shaded = await capture(
            EnhancedRawImage(raw: raw, colorTransform: transform),
          );
          final reference = await capture(
            CustomPaint(
              size: const Size(32, 32),
              painter: _ColorFilterReference(
                program,
                image,
                ImageEnhancement.balanced.strength,
                transform.filter,
              ),
            ),
          );
          var worst = 0;
          for (var i = 0; i < shaded.lengthInBytes; i++) {
            final delta = (shaded.getUint8(i) - reference.getUint8(i)).abs();
            if (delta > worst) worst = delta;
          }
          expect(
            worst,
            lessThanOrEqualTo(2),
            reason: '$filter deepenBlacks=$deepenBlacks',
          );
          compared++;
        }
      }
      expect(compared, 7, reason: 'three effects plus original, with blacks');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  group('sampling, luminance and edge-adaptive method', () {
    Future<ui.Image> strips(WidgetTester tester, List<Color> colors) async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      for (final (x, color) in colors.indexed) {
        canvas.drawRect(
          Rect.fromLTWH(x.toDouble(), 0, 1, 8),
          Paint()..color = color,
        );
      }
      final picture = recorder.endRecording();
      final image = (await tester.runAsync(
        () => picture.toImage(colors.length, 8),
      ))!;
      picture.dispose();
      addTearDown(image.dispose);
      return image;
    }

    // Row 64 of a 128px render of [image], as straight RGBA bytes.
    Future<List<List<int>>> capture(
      WidgetTester tester,
      ui.FragmentProgram program,
      ui.Image image, {
      required ImageEnhancement level,
      FilterQuality sampling = FilterQuality.low,
      ImageEnhancementMethod method = ImageEnhancementMethod.standard,
    }) async {
      const key = Key('method-capture');
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: key,
              child: ImageEnhancementScope(
                level: level,
                method: method,
                program: program,
                child: EnhancedRawImage(
                  raw: RawImage(
                    image: image,
                    width: 128,
                    height: 128,
                    fit: BoxFit.fill,
                    filterQuality: sampling,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final snapshot = await tester
          .renderObject<RenderRepaintBoundary>(find.byKey(key))
          .toImage();
      final data = (await tester.runAsync(
        () => snapshot.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
      ))!;
      snapshot.dispose();
      return [
        for (var x = 0; x < 128; x++)
          [for (var c = 0; c < 3; c++) data.getUint8((64 * 128 + x) * 4 + c)],
      ];
    }

    Future<ui.FragmentProgram> load(WidgetTester tester) async =>
        (await tester.runAsync(
          () => ui.FragmentProgram.fromAsset(
            'assets/shaders/image_enhancement.frag',
          ),
        ))!;

    testWidgets('high quality sampling is no longer capped to bilinear', (
      tester,
    ) async {
      final program = await load(tester);
      final image = await strips(tester, [
        for (final gray in [60, 60, 90, 180, 210, 210, 210, 210])
          Color.fromARGB(255, gray, gray, gray),
      ]);
      final smooth = await capture(
        tester,
        program,
        image,
        level: ImageEnhancement.gentle,
      );
      final high = await capture(
        tester,
        program,
        image,
        level: ImageEnhancement.gentle,
        sampling: FilterQuality.high,
      );
      expect(high, isNot(equals(smooth)));
      // Cubic stays a plausible upscale of the same data: bounded overshoot.
      expect(
        high.expand((rgb) => rgb),
        everyElement(inInclusiveRange(40, 230)),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('sharpening never changes chroma-only edges', (tester) async {
      final program = await load(tester);
      // Equal Rec.709 luminance (about 118/255), different hue.
      final image = await strips(tester, [
        for (var x = 0; x < 8; x++)
          x < 4
              ? const Color.fromARGB(255, 200, 100, 50)
              : const Color.fromARGB(255, 100, 125, 100),
      ]);
      final gentle = await capture(
        tester,
        program,
        image,
        level: ImageEnhancement.gentle,
      );
      final strong = await capture(
        tester,
        program,
        image,
        level: ImageEnhancement.strong,
      );
      for (var x = 0; x < 128; x++) {
        for (var c = 0; c < 3; c++) {
          expect(
            (strong[x][c] - gentle[x][c]).abs(),
            lessThanOrEqualTo(3),
            reason: 'x=$x channel=$c',
          );
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('edge-adaptive steepens real edges and keeps flats', (
      tester,
    ) async {
      final program = await load(tester);
      final image = await strips(tester, [
        for (final gray in [40, 40, 40, 40, 210, 210, 210, 210])
          Color.fromARGB(255, gray, gray, gray),
      ]);
      int transition(List<List<int>> row) =>
          row.where((rgb) => rgb[0] > 70 && rgb[0] < 180).length;
      final standard = await capture(
        tester,
        program,
        image,
        level: ImageEnhancement.balanced,
      );
      final adaptive = await capture(
        tester,
        program,
        image,
        level: ImageEnhancement.balanced,
        method: ImageEnhancementMethod.edgeAdaptive,
      );
      expect(transition(adaptive), lessThan(transition(standard)));
      expect(adaptive.first[0], closeTo(40, 2));
      expect(adaptive.last[0], closeTo(210, 2));
      // Low-contrast texture (a 6/255 step) is not steepened.
      final texture = await strips(tester, [
        for (final gray in [120, 120, 120, 120, 126, 126, 126, 126])
          Color.fromARGB(255, gray, gray, gray),
      ]);
      final flatStandard = await capture(
        tester,
        program,
        texture,
        level: ImageEnhancement.balanced,
      );
      final flatAdaptive = await capture(
        tester,
        program,
        texture,
        level: ImageEnhancement.balanced,
        method: ImageEnhancementMethod.edgeAdaptive,
      );
      for (var x = 0; x < 128; x++) {
        expect(
          (flatAdaptive[x][0] - flatStandard[x][0]).abs(),
          lessThanOrEqualTo(3),
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}

/// The pre-fix rendering: the sharpening shader plus a separate paint filter.
class _ColorFilterReference extends CustomPainter {
  _ColorFilterReference(this.program, this.image, this.strength, this.filter);
  final ui.FragmentProgram program;
  final ui.Image image;
  final double strength;
  final ColorFilter filter;

  @override
  void paint(Canvas canvas, Size size) {
    final shader = program.fragmentShader();
    shader.setImageSampler(0, image, filterQuality: FilterQuality.low);
    configureImageEnhancementShader(
      shader,
      size,
      Size(image.width.toDouble(), image.height.toDouble()),
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      strength,
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = shader
        ..colorFilter = filter,
    );
  }

  @override
  bool shouldRepaint(_ColorFilterReference oldDelegate) => true;
}
