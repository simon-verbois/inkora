import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/widgets/image_enhancement.dart';
import 'package:inkora/core/images/image_enhancement.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_image_effects.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

// Webtoon-style scroll with the display effects people combine: sharpening plus
// "Deepen blacks". Compares the former ColorFilter-beside-shader painting with
// the shader-resident transform on the same device. Profile mode only gives
// meaningful frame times; this is not an acceptance run.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('colour transform with sharpening scroll comparison', (
    tester,
  ) async {
    final program = await ui.FragmentProgram.fromAsset(
      'assets/shaders/image_enhancement.frag',
    );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 800, 1200),
      Paint()..color = const Color(0xFFF3E8CD),
    );
    for (var i = 0; i < 90; i++) {
      canvas.drawRect(
        Rect.fromLTWH(24, 20.0 + i * 12, 700 - (i % 5) * 60, 5),
        Paint()
          ..color = Color.fromARGB(255, 35 + i * 2, 35 + i * 2, 35 + i * 2),
      );
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(800, 1200);
    picture.dispose();
    final transform = visualColorTransform(
      VisualFilter.original,
      deepenBlacks: true,
    )!;
    final timings = <List<int>>[];
    void frames(List<ui.FrameTiming> values) {
      for (final value in values) {
        timings.add([
          value.buildDuration.inMicroseconds,
          value.rasterDuration.inMicroseconds,
        ]);
      }
    }

    binding.addTimingsCallback(frames);
    final results = <Map<String, Object?>>[];
    try {
      // The first phase pays one-off GPU pipeline and upload costs, so it is
      // run and discarded; the comparison then alternates to expose drift.
      for (final variant in [
        'warmup',
        'enhance_only',
        'colour_filter_beside_shader',
        'shader_transform',
        'colour_filter_beside_shader',
        'shader_transform',
        'filter_only',
      ]) {
        final scroll = ScrollController();
        Widget page() => AspectRatio(
          aspectRatio: .66,
          child: switch (variant) {
            'colour_filter_beside_shader' => CustomPaint(
              painter: _FormerPainter(program, image, transform),
            ),
            'shader_transform' || 'warmup' => EnhancedRawImage(
              raw: RawImage(
                image: image,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.high,
              ),
              colorTransform: transform,
            ),
            'filter_only' => ReaderFilteredImage(
              raw: RawImage(
                image: image,
                width: 400,
                height: 600,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.high,
              ),
              filter: transform.filter,
            ),
            _ => EnhancedRawImage(
              raw: RawImage(
                image: image,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.high,
              ),
            ),
          },
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ImageEnhancementScope(
                level: variant == 'filter_only'
                    ? ImageEnhancement.off
                    : ImageEnhancement.balanced,
                program: program,
                child: ListView.builder(
                  controller: scroll,
                  itemCount: 40,
                  itemBuilder: (_, _) => page(),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        debugPrint('COLOUR_PHASE_$variant');
        timings.clear();
        for (var frame = 0; frame < 240; frame++) {
          scroll.jumpTo((frame < 120 ? frame : 240 - frame) * 14.0);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pump(const Duration(milliseconds: 300));
        if (variant != 'warmup') {
          results.add({'variant': variant, 'frames': List.of(timings)});
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
        scroll.dispose();
      }
      binding.reportData = {
        'mode': kProfileMode ? 'profile' : 'debug',
        'refreshRate': tester.view.display.refreshRate,
        'pixelRatio': tester.view.devicePixelRatio,
        'physicalSize': [
          tester.view.physicalSize.width,
          tester.view.physicalSize.height,
        ],
        'results': results,
      };
    } finally {
      binding.removeTimingsCallback(frames);
      image.dispose();
    }
  });
}

/// The pre-fix painting: sharpening shader with a separate paint ColorFilter.
class _FormerPainter extends CustomPainter {
  _FormerPainter(this.program, this.image, this.transform);
  final ui.FragmentProgram program;
  final ui.Image image;
  final ImageColorTransform transform;

  @override
  void paint(Canvas canvas, Size size) {
    final shader = program.fragmentShader();
    shader.setImageSampler(0, image, filterQuality: FilterQuality.low);
    final source = Size(image.width.toDouble(), image.height.toDouble());
    configureImageEnhancementShader(
      shader,
      size,
      source,
      Offset.zero & source,
      ImageEnhancement.balanced.strength,
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = shader
        ..colorFilter = transform.filter,
    );
  }

  @override
  bool shouldRepaint(_FormerPainter oldDelegate) => true;
}
