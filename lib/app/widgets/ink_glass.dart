import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';

/// Fades the glass below it. An [Opacity] around a backdrop filter would give
/// it an empty layer to sample, so each pane fades itself instead.
class InkGlassFade extends InheritedWidget {
  const InkGlassFade({super.key, required this.opacity, required super.child});
  final double opacity;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<InkGlassFade>()?.opacity ?? 1;

  @override
  bool updateShouldNotify(InkGlassFade old) => old.opacity != opacity;
}

/// A floating pane of glass over scrolling content, with the recipe of the
/// Shokz Filler app: a clear pane reads its [backdrop] and, on Impeller, blurs,
/// dims and bends it; a tinted pane is a fill with the same sheen and rim, and
/// costs nothing more than any box. High contrast paints both solid, and with
/// glass effects turned off every pane is a tinted one.
///
/// Use it for the few floating bars, controls and sheets only, never for list
/// or grid items and never over reader pages. Keep [backdrop] to small floating
/// controls; anything large is tinted.
class InkGlass extends StatefulWidget {
  const InkGlass({
    super.key,
    required this.child,
    this.radius = const BorderRadius.all(Radius.circular(InkRadius.pill)),
    this.color,
    this.backdrop = true,
    this.outlined = true,
    this.interactive = false,
  });
  final Widget child;
  final BorderRadius radius;

  /// Fill of the pane, alpha included. The default follows [opacityOf].
  final Color? color;

  /// False skips the backdrop capture altogether.
  final bool backdrop;
  final bool outlined;

  /// Swells and lights up under the finger.
  final bool interactive;

  /// Default fill alpha. The clear pane relies on the shader's tone mapping
  /// and on text shadows for legibility; a tinted pane hides what it covers.
  static double opacityOf(
    Brightness brightness, {
    required bool refracting,
    bool backdrop = true,
  }) {
    if (!backdrop) return .95;
    final dark = brightness == Brightness.dark;
    return refracting ? (dark ? .20 : .35) : (dark ? .70 : .82);
  }

  @override
  State<InkGlass> createState() => _InkGlassState();
}

class _InkGlassState extends State<InkGlass> {
  static Future<ui.FragmentProgram?>? _loading;
  static ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    if (_program case final program?) {
      _shader = program.fragmentShader();
      return;
    }
    (_loading ??= ui.FragmentProgram.fromAsset('assets/shaders/glass.frag')
            .then<ui.FragmentProgram?>((value) => _program = value)
            // Without the shader the pane stays a plain blur.
            .catchError((Object _) => null))
        .then((program) {
          if (mounted && program != null) {
            setState(() => _shader = program.fragmentShader());
          }
        });
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final options = theme.extension<InkoraAccessibility>();
    final solid = options?.highContrast ?? false;
    final backdrop = widget.backdrop && (options?.glassEffects ?? true);
    final shader = backdrop ? _shader : null;
    final fill =
        widget.color ??
        theme.colorScheme.surfaceContainerHigh.withValues(
          alpha: InkGlass.opacityOf(
            theme.brightness,
            refracting: shader != null,
            backdrop: backdrop,
          ),
        );
    final dark = theme.brightness == Brightness.dark;
    final fade = InkGlassFade.of(context);
    final inner = solid || !backdrop
        ? widget.child
        // Labels and icons stay readable over whatever passes behind.
        : IconTheme.merge(
            data: IconThemeData(shadows: _halo(dark)),
            child: DefaultTextStyle.merge(
              style: TextStyle(shadows: _halo(dark)),
              child: widget.child,
            ),
          );
    final content = CustomPaint(
      foregroundPainter: widget.outlined && solid
          ? _Outline(widget.radius, theme.colorScheme.outline)
          : null,
      child: ColoredBox(
        color: solid ? fill.withValues(alpha: 1) : fill,
        child: solid
            ? inner
            : CustomPaint(
                painter: _Sheen(
                  widget.radius,
                  rim: widget.outlined,
                  glow: fill.a < .9,
                ),
                child: inner,
              ),
      ),
    );
    // Kept in the tree at full strength, so that fading never rebuilds the pane.
    final painted = Opacity(opacity: fade, child: content);
    final pane = ClipRRect(
      borderRadius: widget.radius,
      child: solid || !backdrop
          ? painted
          : _Backdrop(
              shader: shader,
              radius: widget.radius.topLeft.x,
              tone: dark ? .67 : -.67,
              pixelRatio: MediaQuery.devicePixelRatioOf(context),
              fade: fade,
              child: painted,
            ),
    );
    final surface = solid
        ? pane
        : CustomPaint(painter: _Shadow(widget.radius, dark, fade), child: pane);
    return widget.interactive && !solid
        ? _Press(radius: widget.radius, child: surface)
        : surface;
  }

  static List<Shadow> _halo(bool dark) => [
    Shadow(
      blurRadius: 3.5,
      color: dark ? const Color(0xB0000000) : const Color(0xB0FFFFFF),
    ),
  ];
}

/// Makes glass feel like a drop: it swells under the finger, lights up where it
/// is touched, and bounces back. Nothing runs while it is not touched.
class _Press extends StatefulWidget {
  const _Press({required this.radius, required this.child});
  final BorderRadius radius;
  final Widget child;

  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> with SingleTickerProviderStateMixin {
  late final _press = AnimationController.unbounded(vsync: this);
  Offset _touch = Offset.zero;
  double _grow = 0;

  void _set(double target) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _press.springTo(target);
  }

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      _touch = event.localPosition;
      // The same few pixels of growth, whatever the size.
      final side = context.size?.longestSide ?? 0;
      _grow = side == 0 ? 0 : (8 / side).clamp(0, .1);
      _set(1);
    },
    onPointerMove: (event) => _touch = event.localPosition,
    onPointerUp: (_) => _set(0),
    onPointerCancel: (_) => _set(0),
    child: AnimatedBuilder(
      animation: _press,
      child: widget.child,
      builder: (context, child) => Transform.scale(
        scale: 1 + _grow * _press.value,
        child: CustomPaint(
          foregroundPainter: _Glow(
            widget.radius,
            _touch,
            _press.value.clamp(0, 1),
          ),
          child: child,
        ),
      ),
    ),
  );
}

class _Glow extends CustomPainter {
  const _Glow(this.radius, this.touch, this.strength);
  final BorderRadius radius;
  final Offset touch;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (strength < .01) return;
    canvas
      ..save()
      ..clipRRect(radius.toRRect(Offset.zero & size).scaleRadii())
      ..drawCircle(
        touch,
        70,
        Paint()
          ..shader = ui.Gradient.radial(touch, 70, [
            Color.fromRGBO(255, 255, 255, .2 * strength),
            const Color(0x00FFFFFF),
          ]),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Glow old) =>
      old.strength != strength || old.touch != touch || old.radius != radius;
}

/// The drop shadow that lifts the pane off the page. It is painted outside the
/// pane only, so the glass never samples its own shadow.
class _Shadow extends CustomPainter {
  const _Shadow(this.radius, this.dark, this.fade);
  final BorderRadius radius;
  final bool dark;
  final double fade;

  @override
  void paint(Canvas canvas, Size size) {
    final pane = radius.toRRect(Offset.zero & size);
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect((Offset.zero & size).inflate(28))
          ..addRRect(pane),
      )
      ..drawRRect(
        pane.shift(const Offset(0, 5)),
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, (dark ? .45 : .2) * fade)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.7),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Shadow old) =>
      old.radius != radius || old.dark != dark || old.fade != fade;
}

/// What makes a fill read as glass: a soft sheen from the top, a faint inner
/// glow and a rim lit from the top left and, by reflection, at the opposite
/// corner.
class _Sheen extends CustomPainter {
  const _Sheen(this.radius, {required this.rim, required this.glow});
  final BorderRadius radius;
  final bool rim, glow;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final pane = radius.toRRect(rect).scaleRadii();
    canvas
      ..save()
      // Strokes straddle the edge and lose their outer half to the clip.
      ..clipRRect(pane)
      ..drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            rect.topCenter,
            rect.bottomCenter,
            const [Color(0x17FFFFFF), Color(0x00FFFFFF), Color(0x08FFFFFF)],
            const [0, .45, 1],
          ),
      );
    final stroke = Paint()..style = PaintingStyle.stroke;
    if (glow) {
      // Fades inwards in steps too faint to show as a frame.
      stroke.color = const Color(0x04FFFFFF);
      for (final width in const [3.0, 6.0, 10.0]) {
        canvas.drawRRect(pane, stroke..strokeWidth = width);
      }
    }
    if (rim) {
      final reach = size.shortestSide * .35;
      canvas.drawRRect(
        pane,
        stroke
          ..strokeWidth = 1.6
          ..color = const Color(0xFFFFFFFF)
          ..shader = ui.Gradient.linear(
            Offset(size.width / 2 - reach, 0),
            Offset(size.width / 2 + reach, size.height),
            const [
              Color(0x9EFFFFFF),
              Color(0x33FFFFFF),
              Color(0x24FFFFFF),
              Color(0x75FFFFFF),
            ],
            const [0, .3, .7, 1],
          ),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Sheen old) =>
      old.radius != radius || old.rim != rim || old.glow != glow;
}

/// The hard edge of a high contrast pane.
class _Outline extends CustomPainter {
  const _Outline(this.radius, this.color);
  final BorderRadius radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    radius.toRRect(Offset.zero & size).deflate(.5),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color,
  );

  @override
  bool shouldRepaint(_Outline old) =>
      old.radius != radius || old.color != color;
}

class _Backdrop extends SingleChildRenderObjectWidget {
  const _Backdrop({
    required this.shader,
    required this.radius,
    required this.tone,
    required this.pixelRatio,
    required this.fade,
    required super.child,
  });
  final ui.FragmentShader? shader;
  final double radius, tone, pixelRatio, fade;

  @override
  _RenderBackdrop createRenderObject(BuildContext context) =>
      _RenderBackdrop()..update(this);

  @override
  void updateRenderObject(BuildContext context, _RenderBackdrop renderObject) =>
      renderObject.update(this);
}

/// A backdrop filter that knows where it is on screen when it paints, which
/// the refraction needs to find the rim of the pane.
class _RenderBackdrop extends RenderProxyBox {
  ui.FragmentShader? _shader;

  /// How far the softening taps reach, and the blur without the shader.
  static const double _sigma = 5;
  double _radius = 0, _tone = 0, _pixelRatio = 1, _fade = 1;
  Rect _painted = Rect.zero;
  bool _watching = false;

  void update(_Backdrop widget) {
    _shader = widget.shader;
    _radius = widget.radius;
    _tone = widget.tone;
    _pixelRatio = widget.pixelRatio;
    _fade = widget.fade;
    markNeedsPaint();
  }

  /// Where the pane is on screen, in physical pixels.
  Rect _screenRect() {
    final rect = MatrixUtils.transformRect(
      getTransformTo(null),
      Offset.zero & size,
    );
    return Rect.fromLTWH(
      rect.left * _pixelRatio,
      rect.top * _pixelRatio,
      rect.width * _pixelRatio,
      rect.height * _pixelRatio,
    );
  }

  /// A page sliding in or a swelling pane moves the glass without repainting
  /// it, while the shader needs its position: follow it on the frames drawn.
  /// Registering schedules no frame, so a still screen costs nothing.
  void _watch() {
    if (_watching) return;
    _watching = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _watching = false;
      if (!attached || !hasSize || _shader == null) return;
      if (_screenRect() != _painted) markNeedsPaint();
      _watch();
    });
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  BackdropFilterLayer? get layer => super.layer as BackdropFilterLayer?;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    // One filter only: OpenGL ES drops a blur composed or stacked with a
    // shader, so the clear pane softens inside the shader.
    var filter = ui.ImageFilter.blur(
      sigmaX: _sigma,
      sigmaY: _sigma,
      tileMode: TileMode.mirror,
    );
    if (_shader case final shader?) {
      _painted = _screenRect();
      _watch();
      final side = _painted.shortestSide;
      // Floats 0 and 1 are the texture size, set by the engine.
      final values = [
        _painted.left,
        _painted.top,
        _painted.width,
        _painted.height,
        math.min(_radius * _pixelRatio, side / 2),
        // Bevel width and how far the rim bends light.
        math.min(18 * _pixelRatio, side / 2),
        math.min(18 * _pixelRatio, side / 2),
        _tone,
        // Radius of the softening taps.
        _sigma * _pixelRatio,
        _fade,
      ];
      for (var i = 0; i < values.length; i++) {
        shader.setFloat(i + 2, values[i]);
      }
      filter = ui.ImageFilter.shader(shader);
    }
    layer = (layer ?? BackdropFilterLayer())..filter = filter;
    context.pushLayer(layer!, super.paint, offset);
  }
}
