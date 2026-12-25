import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/images/image_enhancement.dart';
import '../../features/settings/application/ui_preferences_provider.dart';

final imageEnhancementProgramsProvider = FutureProvider(
  (ref) async => (
    await ui.FragmentProgram.fromAsset('assets/shaders/image_enhancement.frag'),
    ui.ImageFilter.isShaderFilterSupported
        ? await ui.FragmentProgram.fromAsset(
            'assets/shaders/surface_enhancement.frag',
          )
        : null,
  ),
);

/// Load two tiny programs when display enhancement is enabled. Images observe one inherited value,
/// not separate preference/asset futures; MaterialApp and themes stay untouched.
class ImageEnhancementHost extends ConsumerWidget {
  const ImageEnhancementHost({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final level = ref.watch(
      uiPreferencesProvider.select(
        (state) =>
            state.asData?.value.imageEnhancement ?? ImageEnhancement.balanced,
      ),
    );
    final method = ref.watch(
      uiPreferencesProvider.select(
        (state) =>
            state.asData?.value.imageEnhancementMethod ??
            ImageEnhancementMethod.standard,
      ),
    );
    final programs = level == ImageEnhancement.off
        ? null
        : ref.watch(imageEnhancementProgramsProvider).asData?.value;
    return ImageEnhancementScope(
      level: level,
      method: method,
      program: programs?.$1,
      surfaceProgram: programs?.$2,
      child: child,
    );
  }
}

class ImageEnhancementScope extends InheritedWidget {
  const ImageEnhancementScope({
    required this.level,
    required super.child,
    this.method = ImageEnhancementMethod.standard,
    this.program,
    this.surfaceProgram,
    super.key,
  });
  final ImageEnhancement level;
  final ImageEnhancementMethod method;
  final ui.FragmentProgram? program, surfaceProgram;

  static ImageEnhancementScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ImageEnhancementScope>();
  static ImageEnhancement levelOf(BuildContext context) =>
      maybeOf(context)?.level ?? ImageEnhancement.off;

  @override
  bool updateShouldNotify(ImageEnhancementScope oldWidget) =>
      level != oldWidget.level ||
      method != oldWidget.method ||
      program != oldWidget.program ||
      surfaceProgram != oldWidget.surfaceProgram;
}

/// The hardware sampler stays at bilinear (or nearest): the shader evaluates
/// the cubic kernel itself when [FilterQuality.high] is requested, so the
/// reader's "Image scaling" choice is honoured instead of being capped.
FilterQuality enhancementSamplingFor(FilterQuality requested) =>
    requested == FilterQuality.none ? FilterQuality.none : FilterQuality.low;

/// Interpolation the shader applies for [requested]: 0 nearest, 1 bilinear,
/// 2 cubic (Catmull-Rom).
double enhancementSamplingMode(FilterQuality requested) => switch (requested) {
  FilterQuality.none => 0,
  FilterQuality.low || FilterQuality.medium => 1,
  FilterQuality.high => 2,
};

/// A display colour transform in both forms the renderers need: the 4x5
/// [matrix] fed to the sharpening shader, and the equivalent [filter] for plain
/// images. Instances are cached and compared by identity.
final class ImageColorTransform {
  ImageColorTransform(List<double> matrix)
    : assert(matrix.length == 20),
      matrix = List.unmodifiable(matrix),
      filter = ColorFilter.matrix(matrix);

  final List<double> matrix;
  final ColorFilter filter;
}

/// Paint the already decoded image directly. No second image, bitmap cache,
/// saveLayer, readback or network request is introduced for pages or covers.
class EnhancedRawImage extends StatefulWidget {
  const EnhancedRawImage({
    required this.raw,
    this.fallback,
    this.colorTransform,
    super.key,
  });
  final RawImage raw;
  final Widget? fallback;
  final ImageColorTransform? colorTransform;

  @override
  State<EnhancedRawImage> createState() => _EnhancedRawImageState();
}

class _EnhancedRawImageState extends State<EnhancedRawImage> {
  ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;
  ui.Image? _image;
  FilterQuality? _sampling;
  double _strength = 0;
  ImageEnhancementMethod _method = ImageEnhancementMethod.standard;

  void _clear() {
    _shader?.dispose();
    _shader = null;
    _program = null;
    _image = null;
    _sampling = null;
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = ImageEnhancementScope.maybeOf(context);
    final raw = widget.raw;
    final image = raw.image;
    final strength = scope?.level.strength ?? 0;
    // Preserve unusual RawImage paint semantics rather than silently changing
    // them. The application's page/cover images use the supported normal path.
    if (strength == 0 ||
        scope?.program == null ||
        image == null ||
        raw.color != null ||
        raw.opacity != null ||
        raw.centerSlice != null ||
        raw.repeat != ImageRepeat.noRepeat ||
        raw.matchTextDirection) {
      _clear();
      return widget.fallback ?? raw;
    }
    if (_program != scope!.program) {
      _clear();
      _program = scope.program;
      _shader = _program!.fragmentShader();
    }
    final sampling = enhancementSamplingFor(raw.filterQuality);
    if (_image != image || _sampling != sampling) {
      _shader!.setImageSampler(0, image, filterQuality: sampling);
      _image = image;
      _sampling = sampling;
    }
    _strength = strength;
    // Edge steepening needs smooth interpolation; nearest keeps pixel edges.
    _method = raw.filterQuality == FilterQuality.none
        ? ImageEnhancementMethod.standard
        : scope.method;
    return ConstrainedBox(
      constraints: BoxConstraints.tightFor(
        width: raw.width,
        height: raw.height,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.constrainSizeAndAttemptToPreserveAspectRatio(
            Size(image.width / raw.scale, image.height / raw.scale),
          );
          return SizedBox.fromSize(
            size: size,
            child: CustomPaint(
              painter: _EnhancedPainter(
                raw,
                _shader!,
                _strength,
                _method,
                widget.colorTransform,
                raw.alignment.resolve(Directionality.of(context)),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _EnhancedPainter extends CustomPainter {
  _EnhancedPainter(
    this.raw,
    this.shader,
    this.strength,
    this.method,
    this.transform,
    this.alignment,
  );
  final RawImage raw;
  final ui.FragmentShader shader;
  final double strength;
  final ImageEnhancementMethod method;
  final ImageColorTransform? transform;
  final Alignment alignment;

  @override
  void paint(Canvas canvas, Size size) {
    final image = raw.image!;
    final actual = Size(image.width.toDouble(), image.height.toDouble());
    final fitted = applyBoxFit(
      raw.fit ?? BoxFit.scaleDown,
      actual / raw.scale,
      size,
    );
    final source = alignment.inscribe(
      fitted.source * raw.scale,
      Offset.zero & actual,
    );
    final target = alignment.inscribe(fitted.destination, Offset.zero & size);
    if (target.isEmpty) return;
    configureImageEnhancementShader(
      shader,
      target.size,
      actual,
      source,
      strength,
      colorMatrix: transform?.matrix,
      sampling: raw.filterQuality,
      method: method,
    );
    // The colour transform lives in the shader: a ColorFilter beside a runtime
    // effect makes Impeller render an offscreen texture on every repaint.
    final paint = Paint()
      ..shader = shader
      ..invertColors = raw.invertColors;
    canvas.save();
    canvas.translate(target.left, target.top);
    canvas.drawRect(Offset.zero & target.size, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EnhancedPainter oldDelegate) =>
      oldDelegate.raw.image != raw.image ||
      oldDelegate.shader != shader ||
      oldDelegate.strength != strength ||
      oldDelegate.method != method ||
      oldDelegate.transform != transform ||
      oldDelegate.raw.fit != raw.fit ||
      oldDelegate.raw.scale != raw.scale ||
      oldDelegate.raw.filterQuality != raw.filterQuality ||
      oldDelegate.raw.invertColors != raw.invertColors ||
      oldDelegate.alignment != alignment;
}

/// Map the sharpening shader's local coordinates to the decoded image.
void configureImageEnhancementShader(
  ui.FragmentShader shader,
  Size target,
  Size image,
  Rect source,
  double strength, {
  List<double>? colorMatrix,
  FilterQuality sampling = FilterQuality.low,
  ImageEnhancementMethod method = ImageEnhancementMethod.standard,
}) {
  shader
    ..setFloat(0, target.width)
    ..setFloat(1, target.height)
    ..setFloat(2, image.width)
    ..setFloat(3, image.height)
    ..setFloat(4, source.left)
    ..setFloat(5, source.top)
    ..setFloat(6, source.width)
    ..setFloat(7, source.height)
    ..setFloat(8, strength);
  // RGB rows and offsets of a ColorFilter.matrix; the alpha row is identity in
  // every display transform. Offsets are 0..255 in the filter, 0..1 here.
  final m = colorMatrix;
  for (var row = 0; row < 3; row++) {
    for (var column = 0; column < 3; column++) {
      shader.setFloat(
        9 + row * 3 + column,
        m == null ? (row == column ? 1 : 0) : m[row * 5 + column],
      );
    }
    shader.setFloat(18 + row, m == null ? 0 : m[row * 5 + 4] / 255);
  }
  shader
    ..setFloat(21, enhancementSamplingMode(sampling))
    ..setFloat(
      22,
      method == ImageEnhancementMethod.edgeAdaptive &&
              sampling != FilterQuality.none
          ? 1
          : 0,
    );
}

/// A single bounded PDF viewport filter. Unsupported backends keep the original
/// native-quality PDF surface; no bitmap capture or page cache is created here.
class EnhancedDocumentSurface extends StatefulWidget {
  const EnhancedDocumentSurface({required this.child, super.key});
  final Widget child;
  @override
  State<EnhancedDocumentSurface> createState() =>
      _EnhancedDocumentSurfaceState();
}

class _EnhancedDocumentSurfaceState extends State<EnhancedDocumentSurface> {
  ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;
  ui.ImageFilter? _filter;
  double _strength = 0;

  void _clear() {
    _filter = null;
    _shader?.dispose();
    _shader = null;
    _program = null;
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = ImageEnhancementScope.maybeOf(context);
    final strength = scope?.level.strength ?? 0;
    if (strength == 0 ||
        scope?.surfaceProgram == null ||
        !ui.ImageFilter.isShaderFilterSupported) {
      _clear();
      return widget.child;
    }
    if (_program != scope!.surfaceProgram || _strength != strength) {
      _clear();
      _program = scope.surfaceProgram;
      _shader = _program!.fragmentShader()..setFloat(2, strength);
      _filter = ui.ImageFilter.shader(_shader!);
      _strength = strength;
    }
    return ImageFiltered(imageFilter: _filter!, child: widget.child);
  }
}
