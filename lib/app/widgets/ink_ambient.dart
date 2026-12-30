import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/inkora_theme.dart';

/// Soft colored lights on the page behind tinted glass, which has nothing to
/// show on a flat color. Painted once; absent on pure black, in high contrast
/// and with glass effects turned off. They stay below the toolbar band, where the page keeps the flat
/// color that the toolbar's veil fades into.
class InkAmbient extends StatelessWidget {
  const InkAmbient({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final page = theme.scaffoldBackgroundColor;
    final options = theme.extension<InkoraAccessibility>();
    final plain =
        page == const Color(0xFF000000) ||
        (options?.highContrast ?? false) ||
        !(options?.glassEffects ?? true);
    return ColoredBox(
      color: page,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (!plain)
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _Lights(
                    InkoraTheme.brandColorOf(context),
                    theme.brightness == Brightness.dark ? .16 : .24,
                  ),
                ),
              ),
            ),
          child,
        ],
      ),
    );
  }
}

class _Lights extends CustomPainter {
  const _Lights(this.brand, this.strength);
  final Color brand;
  final double strength;

  static const double _clear = 64;

  @override
  void paint(Canvas canvas, Size size) {
    final base = HSLColor.fromColor(brand).withSaturation(.7).withLightness(.6);
    // Hue shift from the brand, then center as a fraction of the page.
    for (final (shift, x, y) in [
      (0.0, .08, .26),
      (-55.0, 1.0, .5),
      (190.0, 0.0, .82),
    ]) {
      final color = base.withHue((base.hue + shift) % 360).toColor();
      final center = Offset(size.width * x, size.height * y);
      final radius = math.min(size.longestSide * .38, center.dy - _clear);
      if (radius <= 0) continue;
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: strength),
              color.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_Lights old) =>
      old.brand != brand || old.strength != strength;
}
