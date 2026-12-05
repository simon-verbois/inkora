import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../app/widgets/image_enhancement.dart';
import '../domain/content_key.dart';
import 'reader_curl_texture_cache.dart';
import 'reader_page_fold.dart';
import 'reader_page_image.dart';

/// Image and screen geometry retained only for the active turn.
class ReaderCurlPage {
  ReaderCurlPage(
    RawImage raw,
    this.imageRect,
    this.bounds,
    this.transform, {
    this.content,
    this.enhancement,
    this.strength = 0,
    this.pixelRatio = 1,
  }) : sampling = raw.filterQuality,
       _invertColors = raw.invertColors,
       _source = raw.image!.clone();

  final FilterQuality sampling;
  final Rect imageRect;
  final Rect bounds;
  final ImageColorTransform? transform;
  ColorFilter? get filter => transform?.filter;

  /// Decoded page identity; null in synthetic tests, which skip the cache.
  final ContentKey? content;
  final ui.FragmentProgram? enhancement;
  final double strength;

  /// Logical-to-device scale used to keep the prepared sheet no larger than
  /// the pixels it is drawn into.
  final double pixelRatio;
  final bool _invertColors;
  final ui.Image _source;
  ui.Image? _paintedImage;
  ui.ImageShader? _texture;

  ui.Image get _image {
    if (enhancement == null && filter == null && !_invertColors) return _source;
    return _paintedImage ??= _createImage();
  }

  ui.ImageShader get texture => _texture ??= ui.ImageShader(
    _image,
    TileMode.clamp,
    TileMode.clamp,
    Matrix4.identity().storage,
    filterQuality: sampling,
  );

  /// Renders the display-effect sheet now so the first animated frame of a
  /// fold does not pay for it. Repeated turns reuse the texture cache.
  void warm() {
    if (enhancement == null && filter == null && !_invertColors) return;
    _paintedImage ??= _createImage();
  }

  ui.Image _createImage() {
    if (content == null) return _renderTexture();
    final geometry = _geometry();
    final key = _textureKey(geometry);
    final cached = ReaderCurlTextureCache.acquire(key);
    if (cached != null) return cached.clone();
    final rendered = _renderTexture(geometry);
    ReaderCurlTextureCache.store(key, rendered);
    return rendered.clone();
  }

  ({Rect visible, int width, int height}) _geometry() {
    final visible = Rect.fromPoints(
      _texel(bounds.topLeft, imageRect, _source),
      _texel(bounds.bottomRight, imageRect, _source),
    );
    final sourceWidth = visible.width.round().clamp(1, _source.width).toInt();
    final sourceHeight = visible.height
        .round()
        .clamp(1, _source.height)
        .toInt();
    // Never render more texels than the sheet covers on screen, and never
    // upscale beyond the decoded source.
    final deviceWidth = (bounds.width * pixelRatio).round();
    final deviceHeight = (bounds.height * pixelRatio).round();
    return (
      visible: visible,
      width: math.min(math.max(1, deviceWidth), sourceWidth),
      height: math.min(math.max(1, deviceHeight), sourceHeight),
    );
  }

  ReaderCurlTextureKey _textureKey(
    ({Rect visible, int width, int height}) geometry,
  ) => ReaderCurlTextureKey(
    content: content!,
    sourceWidth: _source.width,
    sourceHeight: _source.height,
    sampling: sampling,
    filter: filter,
    invertColors: _invertColors,
    strength: (strength * 1000).round(),
    sourceVisible: geometry.visible,
    width: geometry.width,
    height: geometry.height,
  );

  ui.Image _renderTexture([({Rect visible, int width, int height})? geometry]) {
    final sheet = geometry ?? _geometry();
    final target = Rect.fromLTWH(
      0,
      0,
      sheet.width.toDouble(),
      sheet.height.toDouble(),
    );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, target);
    final paint = Paint()
      ..filterQuality = sampling
      ..invertColors = _invertColors;
    final shader = enhancement?.fragmentShader();
    if (shader == null) {
      canvas.drawImageRect(
        _source,
        sheet.visible,
        target,
        paint..colorFilter = filter,
      );
    } else {
      final size = Size(_source.width.toDouble(), _source.height.toDouble());
      shader.setImageSampler(
        0,
        _source,
        filterQuality: enhancementSamplingFor(sampling),
      );
      configureImageEnhancementShader(
        shader,
        target.size,
        size,
        sheet.visible,
        strength,
        transform?.matrix,
      );
      // The shader applies the colour transform itself; see EnhancedRawImage.
      canvas.drawRect(target, paint..shader = shader);
    }
    // Resolve display effects once per turn. The mesh and the flat sections
    // sample the same temporary texture without CPU readback.
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(sheet.width, sheet.height);
    } finally {
      picture.dispose();
      shader?.dispose();
    }
  }

  static List<ReaderCurlPage> capture(
    Element spread,
    Size size,
    ImageEnhancementScope? enhancement,
    double pixelRatio,
  ) {
    final root = spread.renderObject! as RenderBox;
    final viewport = Offset.zero & size;
    final pages = <ReaderCurlPage>[];
    void visit(Element element) {
      final page = element.widget;
      if (page is! ReaderPageImage) {
        element.visitChildElements(visit);
        return;
      }
      final slot = element.renderObject! as RenderBox;
      final clip = MatrixUtils.transformRect(
        slot.getTransformTo(root),
        Offset.zero & slot.size,
      ).intersect(viewport);
      if (clip.isEmpty) return;
      void findImage(Element child) {
        final widget = child.widget;
        if (widget is! EnhancedRawImage) {
          child.visitChildElements(findImage);
          return;
        }
        final raw = widget.raw;
        final box = child.renderObject! as RenderBox;
        final rect = MatrixUtils.transformRect(
          box.getTransformTo(root),
          Offset.zero & box.size,
        );
        final bounds = clip.intersect(rect);
        if (raw.image != null && !bounds.isEmpty) {
          final strength = enhancement?.level.strength ?? 0;
          pages.add(
            ReaderCurlPage(
              raw,
              rect,
              bounds,
              widget.colorTransform,
              content: page.manifest.key(page.index),
              enhancement: strength > 0 ? enhancement?.program : null,
              strength: strength,
              pixelRatio: pixelRatio,
            ),
          );
        }
      }

      element.visitChildElements(findImage);
    }

    spread.visitChildElements(visit);
    return pages;
  }

  Offset texel(Offset point) {
    final image = _image;
    return _texel(point, identical(image, _source) ? imageRect : bounds, image);
  }

  static Offset _texel(Offset point, Rect rect, ui.Image image) => Offset(
    (point.dx - rect.left) * image.width / rect.width,
    (point.dy - rect.top) * image.height / rect.height,
  );

  void paint(Canvas canvas) {
    canvas.drawImageRect(
      _image,
      Rect.fromPoints(texel(bounds.topLeft), texel(bounds.bottomRight)),
      bounds,
      Paint()..filterQuality = sampling,
    );
  }

  void dispose() {
    _texture?.dispose();
    _paintedImage?.dispose();
    _source.dispose();
  }
}

/// The two spreads share the reader's existing decoded images for one turn.
class ReaderPageCurl {
  ReaderPageCurl({
    required this.from,
    required this.to,
    required this.target,
    required this.size,
    required this.background,
    required this.sign,
    this.grabY,
    required this.twoPages,
  }) {
    front = outerPage(from, sign);
    back = twoPages && to.length == 2 ? outerPage(to, -sign) : null;
  }

  final List<ReaderCurlPage> from;
  final List<ReaderCurlPage> to;
  final int target;
  final Size size;
  final Color background;
  final double sign;
  final double? grabY;
  double dragY = 0;
  ({double pull, double tangent, Duration duration})? _release;
  final bool twoPages;
  late final ReaderCurlPage front;
  late final ReaderCurlPage? back;

  static ReaderCurlPage outerPage(List<ReaderCurlPage> pages, double sign) =>
      pages.reduce(
        (first, second) =>
            sign * (first.bounds.center.dx - second.bounds.center.dx) > 0
            ? first
            : second,
      );

  double get spine => sign > 0 ? front.bounds.left : front.bounds.right;

  void release(double progress, double velocityY, Duration duration) {
    final weight = _grabWeight(progress);
    final height = front.bounds.height;
    final travel = velocityY * duration.inMicroseconds / 1000000;
    _release = (
      pull: dragY * weight,
      // The Hermite tangent contributes at most 4/27 of its value.
      tangent: travel.clamp(-height * .54, height * .54) * weight,
      duration: duration,
    );
  }

  static double _grabWeight(double progress) {
    final start = (progress / .055).clamp(0.0, 1.0);
    return start * start;
  }

  double _pull(double progress, Duration elapsed, double height) {
    if (grabY == null) return -height * .15 * math.sin(math.pi * progress);
    final release = _release;
    if (release == null) return dragY * _grabWeight(progress);
    final t = (elapsed.inMicroseconds / release.duration.inMicroseconds).clamp(
      0.0,
      1.0,
    );
    final left = 1 - t;
    // Join the finger's motion to a flat sheet with zero landing velocity.
    return left * left * (release.pull * (1 + 2 * t) + release.tangent * t);
  }

  ReaderPageFold fold(double progress, {Duration elapsed = Duration.zero}) {
    final bounds = front.bounds;
    var grab = ((grabY ?? bounds.bottom) - bounds.top).clamp(
      0.0,
      bounds.height,
    );
    if (grab < bounds.height * .14) grab = 0;
    if (grab > bounds.height * .86) grab = bounds.height;
    return ReaderPageFold(
      size: bounds.size,
      grabY: grab,
      progress: progress,
      dragY: _pull(progress, elapsed, bounds.height),
    );
  }

  Offset screen(Offset point) =>
      Offset(spine + sign * point.dx, front.bounds.top + point.dy);

  void dispose() {
    for (final page in [...from, ...to]) {
      page.dispose();
    }
  }
}

class ReaderPageCurlPainter extends CustomPainter {
  ReaderPageCurlPainter(this.motion, this.current) : super(repaint: motion);

  final AnimationController motion;
  final ReaderPageCurl? Function() current;
  // A rectangle clipped by two planes has at most six vertices.
  static const _maxVertices = 13 * 12;
  final _positions = Float32List(_maxVertices * 2);
  final _coordinates = Float32List(_maxVertices * 2);
  final _paperColors = Int32List(_maxVertices);
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final curl = current();
    final progress = motion.value;
    if (curl == null || curl.size != size || progress <= 0) return;

    final viewport = Offset.zero & size;
    canvas.clipRect(viewport);
    canvas.drawRect(viewport, Paint()..color = curl.background);
    if (progress >= 1) {
      _paintSpread(canvas, curl.to, viewport);
      return;
    }

    final fold = curl.fold(
      progress,
      elapsed: motion.lastElapsedDuration ?? Duration.zero,
    );
    if (curl.twoPages) {
      final center = curl.spine.clamp(0.0, size.width);
      final start = Rect.fromLTRB(0, 0, center, size.height);
      final end = Rect.fromLTRB(center, 0, size.width, size.height);
      final exposed = curl.sign > 0 ? end : start;
      _paintSpread(canvas, curl.to, exposed);
      _paintSpread(canvas, curl.from, curl.sign > 0 ? start : end);
    } else {
      _paintSpread(canvas, curl.to, viewport);
    }
    final shadow = _shadow(curl, fold);
    if (shadow != null) {
      canvas.drawRect(viewport, _paint..shader = shadow);
      _paint.shader = null;
    }

    // The unbent front uses the same image draw and sampling as the underlay.
    // Its clip meets the first curved strip at the start of the bend.
    final flat = fold.band(double.negativeInfinity, 0);
    if (flat.length >= 3) {
      canvas.save();
      canvas.clipPath(
        Path()..addPolygon(flat.map(curl.screen).toList(), true),
        doAntiAlias: false,
      );
      curl.front.paint(canvas);
      canvas.restore();
    }
    _face(canvas, curl, fold, progress, back: false);
    _face(canvas, curl, fold, progress, back: true);
  }

  ui.Gradient? _shadow(ReaderPageCurl curl, ReaderPageFold fold) {
    final feather = fold.radius * 1.25;
    if (feather < .5) return null;
    // Along the curved sheet's silhouette, depth is constant. Its projected
    // tangent therefore gives one continuous shadow on the exposed paper.
    final tangent = fold.perspective(
      fold.axis + fold.normal * (math.pi * fold.radius / 2),
    );
    final start = curl.screen(tangent - fold.normal * (feather * .22));
    final end = curl.screen(tangent + fold.normal * feather);
    final alpha = .23 * fold.lift;
    return ui.Gradient.linear(
      start,
      end,
      [
        const Color(0x00000000),
        Color.from(alpha: alpha, red: 0, green: 0, blue: 0),
        Color.from(alpha: alpha * .32, red: 0, green: 0, blue: 0),
        const Color(0x00000000),
      ],
      const [0, .23, .60, 1],
    );
  }

  void _face(
    Canvas canvas,
    ReaderPageCurl curl,
    ReaderPageFold fold,
    double progress, {
    required bool back,
  }) {
    final showThrough = back && curl.back == null;
    final texture = back ? curl.back ?? curl.front : curl.front;
    final rect = texture.bounds;
    final forward = back && !showThrough ? curl.sign < 0 : curl.sign > 0;
    final opposite = curl.back?.bounds;
    final landing = opposite != null
        ? ((progress - .85) / .15).clamp(0.0, 1.0)
        : 0.0;
    final blend = landing * landing * (3 - 2 * landing);
    final inset = opposite == null
        ? 0.0
        : curl.sign > 0
        ? curl.spine - opposite.right
        : opposite.left - curl.spine;
    final transition = math.max(1.0, inset.abs() * 2);
    var count = 0;
    for (final point in fold.triangles(back: back)) {
      final u = point.dx / fold.size.width;
      final sample = Offset(
        rect.left + rect.width * (forward ? u : 1 - u),
        rect.top + rect.height * point.dy / fold.size.height,
      );
      final position = fold.perspective(point);
      var projected = curl.screen(position);
      if (opposite != null && blend > 0 && position.dx < 0) {
        // Fit a mixed-size verso as it lands, using the same screen-space
        // mapping for both faces so the silhouette never pulls apart.
        final x = position.dx * opposite.width / fold.size.width - inset;
        final y =
            opposite.top + position.dy * opposite.height / fold.size.height;
        projected = Offset.lerp(
          projected,
          Offset(curl.spine + curl.sign * x, y),
          blend * math.min(1.0, -position.dx / transition),
        )!;
      }
      _positions[count * 2] = projected.dx;
      _positions[count * 2 + 1] = projected.dy;
      final pixel = texture.texel(sample);
      _coordinates[count * 2] = pixel.dx;
      _coordinates[count * 2 + 1] = pixel.dy;
      final shade = fold.lift * math.sin(fold.angle(point));
      if (showThrough) {
        final grey = (247 - 42 * shade).round();
        _paperColors[count] = Color.fromARGB(218, grey, grey, grey).toARGB32();
      } else {
        _paperColors[count] = (shade * (back ? 82 : 58)).round() << 24;
      }
      count++;
    }
    if (count == 0) return;
    final positions = Float32List.sublistView(_positions, 0, count * 2);
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      positions,
      textureCoordinates: Float32List.sublistView(_coordinates, 0, count * 2),
    );
    canvas.drawVertices(
      vertices,
      BlendMode.src,
      _paint..shader = texture.texture,
    );
    vertices.dispose();
    _paint.shader = null;
    final paper = ui.Vertices.raw(
      ui.VertexMode.triangles,
      positions,
      colors: Int32List.sublistView(_paperColors, 0, count),
    );
    canvas.drawVertices(paper, BlendMode.dst, _paint);
    paper.dispose();
  }

  void _paintSpread(Canvas canvas, List<ReaderCurlPage> pages, Rect clip) {
    canvas.save();
    canvas.clipRect(clip);
    for (final page in pages) {
      page.paint(canvas);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ReaderPageCurlPainter oldDelegate) => false;
}
