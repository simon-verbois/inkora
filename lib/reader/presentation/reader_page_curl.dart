import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../app/widgets/image_enhancement.dart';
import 'reader_page_image.dart';
import 'reader_page_fold.dart';

/// A retained handle to an image that the spread has already decoded.
class ReaderCurlPage {
  ReaderCurlPage(RawImage raw, this.imageRect, this.bounds, this.filter)
    : sampling = raw.filterQuality,
      invertColors = raw.invertColors,
      image = raw.image!.clone(),
      texture = ui.ImageShader(
        raw.image!,
        TileMode.clamp,
        TileMode.clamp,
        Matrix4.identity().storage,
        filterQuality: raw.filterQuality,
      );

  final FilterQuality sampling;
  final bool invertColors;
  final ColorFilter? filter;
  final Rect imageRect;
  final Rect bounds;
  final ui.Image image;
  final ui.ImageShader texture;

  static List<ReaderCurlPage> capture(Element spread, Size size) {
    final root = spread.renderObject! as RenderBox;
    final viewport = Offset.zero & size;
    final pages = <ReaderCurlPage>[];
    void visit(Element element) {
      if (element.widget is! ReaderPageImage) {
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
          pages.add(ReaderCurlPage(raw, rect, bounds, widget.colorFilter));
        }
      }

      element.visitChildElements(findImage);
    }

    spread.visitChildElements(visit);
    return pages;
  }

  Offset texel(Offset point) => Offset(
    (point.dx - imageRect.left) * image.width / imageRect.width,
    (point.dy - imageRect.top) * image.height / imageRect.height,
  );

  void paint(Canvas canvas) {
    canvas.drawImageRect(
      image,
      Rect.fromPoints(texel(bounds.topLeft), texel(bounds.bottomRight)),
      bounds,
      Paint()
        ..filterQuality = sampling
        ..colorFilter = filter
        ..invertColors = invertColors,
    );
  }

  void dispose() {
    texture.dispose();
    image.dispose();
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
    front = from.reduce(
      (first, second) =>
          sign * (first.bounds.center.dx - second.bounds.center.dx) > 0
          ? first
          : second,
    );
    final opposite = to.where(
      (page) => sign * (page.bounds.center.dx - spine) < 0,
    );
    back = twoPages ? opposite.firstOrNull : null;
  }

  final List<ReaderCurlPage> from;
  final List<ReaderCurlPage> to;
  final int target;
  final Size size;
  final Color background;
  final double sign;
  final double? grabY;
  double dragY = 0;
  (double, bool)? release;
  final bool twoPages;
  late final ReaderCurlPage front;
  late final ReaderCurlPage? back;

  double get spine => sign > 0 ? front.bounds.left : front.bounds.right;

  ReaderPageFold fold(double progress) {
    final bounds = front.bounds;
    final fromBottom = grabY == null;
    var grab = ((grabY ?? bounds.bottom) - bounds.top).clamp(
      0.0,
      bounds.height,
    );
    if (grab < bounds.height * .14) grab = 0;
    if (grab > bounds.height * .86) grab = bounds.height;
    final settle = release;
    final follow = switch (settle) {
      (final start, true) => (1 - progress) / math.max(.001, 1 - start),
      (final start, false) => progress / math.max(.001, start),
      null => 1.0,
    };
    final pull = fromBottom
        ? -bounds.height * .15 * math.sin(math.pi * progress)
        : dragY * follow.clamp(0.0, 1.0) * (progress / .055).clamp(0.0, 1.0);
    return ReaderPageFold(
      size: bounds.size,
      grabY: grab,
      progress: progress,
      dragY: pull,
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

  final Animation<double> motion;
  final ReaderPageCurl? Function() current;
  // A rectangle clipped by two planes has at most six vertices.
  static const _maxVertices = 13 * 12;
  final _positions = Float32List(_maxVertices * 2);
  final _coordinates = Float32List(_maxVertices * 2);
  final _colors = Int32List(_maxVertices);
  final _paperColors = Int32List(_maxVertices);
  final _paint = Paint();
  final _castPath = Path();

  @override
  void paint(Canvas canvas, Size size) {
    final curl = current();
    final progress = motion.value;
    if (curl == null || curl.size != size || progress <= 0) return;

    final viewport = Offset.zero & size;
    canvas.clipRect(viewport);
    canvas.drawRect(viewport, Paint()..color = curl.background);
    if (curl.twoPages) {
      final center = curl.spine.clamp(0.0, size.width);
      final start = Rect.fromLTRB(0, 0, center, size.height);
      final end = Rect.fromLTRB(center, 0, size.width, size.height);
      _paintSpread(canvas, curl.to, curl.sign > 0 ? end : start);
      _paintSpread(canvas, curl.from, curl.sign > 0 ? start : end);
    } else {
      _paintSpread(canvas, curl.to, viewport);
    }

    final fold = curl.fold(progress);
    final shadowEnd = fold.radius + fold.size.width * .12 * fold.lift;
    _creaseShadow(canvas, curl, fold, fold.radius, shadowEnd);
    _face(canvas, curl, fold, back: false);
    _castShadow(canvas, curl, fold);
    _face(canvas, curl, fold, back: true);
  }

  void _creaseShadow(
    Canvas canvas,
    ReaderPageCurl curl,
    ReaderPageFold fold,
    double start,
    double end,
  ) {
    if (end - start < .5) return;
    final points = fold.band(start, end);
    if (points.length < 3) return;
    final path = Path()..addPolygon(points.map(curl.screen).toList(), true);
    canvas.drawPath(
      path,
      _paint
        ..shader = ui.Gradient.linear(
          curl.screen(fold.axis + fold.normal * start),
          curl.screen(fold.axis + fold.normal * end),
          [
            Color.from(alpha: .33 * fold.lift, red: 0, green: 0, blue: 0),
            Color.from(alpha: .12 * fold.lift, red: 0, green: 0, blue: 0),
            const Color(0x00000000),
          ],
          const [0, .5, 1],
        ),
    );
    _paint.shader = null;
  }

  void _castShadow(Canvas canvas, ReaderPageCurl curl, ReaderPageFold fold) {
    final feather = fold.radius * .7;
    if (feather < .5) return;
    final flap = fold.band(math.pi * fold.radius / 2, double.infinity);
    if (flap.length < 3) return;
    final outline = <Offset>[];
    for (var index = 0; index < flap.length; index++) {
      final start = flap[index];
      final end = flap[(index + 1) % flap.length];
      for (var step = 0; step < 4; step++) {
        final point = Offset.lerp(start, end, step * .25)!;
        final depth = fold.depth(point);
        outline.add(
          curl.screen(
            fold.perspective(point) + Offset(.46 * depth, .28 * depth),
          ),
        );
      }
    }
    _castPath
      ..reset()
      ..addPolygon(outline, true);
    final umbra = Color.fromARGB((fold.lift * 52).round(), 0, 0, 0);
    canvas.drawPath(_castPath, _paint..color = umbra);
    _paint.color = const Color(0xFF000000);

    var signedArea = 0.0;
    for (var index = 0; index < outline.length; index++) {
      final point = outline[index];
      final next = outline[(index + 1) % outline.length];
      signedArea += point.dx * next.dy - next.dx * point.dy;
    }
    final direction = signedArea > 0 ? 1.0 : -1.0;
    Offset outward(Offset edge) =>
        Offset(edge.dy, -edge.dx) * (direction / math.max(.001, edge.distance));
    final outer = List.generate(outline.length, (index) {
      final point = outline[index];
      final before =
          point - outline[(index + outline.length - 1) % outline.length];
      final after = outline[(index + 1) % outline.length] - point;
      final normal = outward(before) + outward(after);
      return point + normal * (feather / math.max(1, normal.distance));
    });
    var count = 0;
    final ink = umbra.toARGB32();
    void vertex(Offset point, int color) {
      _positions[count * 2] = point.dx;
      _positions[count * 2 + 1] = point.dy;
      _colors[count++] = color;
    }

    for (var i = 0; i < outline.length; i++) {
      final next = (i + 1) % outline.length;
      vertex(outline[i], ink);
      vertex(outer[i], 0);
      vertex(outline[next], ink);
      vertex(outline[next], ink);
      vertex(outer[i], 0);
      vertex(outer[next], 0);
    }
    final penumbra = ui.Vertices.raw(
      ui.VertexMode.triangles,
      Float32List.sublistView(_positions, 0, count * 2),
      colors: Int32List.sublistView(_colors, 0, count),
    );
    canvas.drawVertices(penumbra, BlendMode.dst, _paint);
    penumbra.dispose();
  }

  void _face(
    Canvas canvas,
    ReaderPageCurl curl,
    ReaderPageFold fold, {
    required bool back,
  }) {
    final showThrough = back && curl.back == null;
    final texture = back ? curl.back ?? curl.front : curl.front;
    final rect = texture.bounds;
    final forward = back && !showThrough ? curl.sign < 0 : curl.sign > 0;
    var count = 0;
    for (final point in fold.triangles(back: back)) {
      final projected = curl.screen(fold.perspective(point));
      _positions[count * 2] = projected.dx;
      _positions[count * 2 + 1] = projected.dy;
      final u = point.dx / fold.size.width;
      final pixel = texture.texel(
        Offset(
          rect.left + rect.width * (forward ? u : 1 - u),
          rect.top + rect.height * point.dy / fold.size.height,
        ),
      );
      _coordinates[count * 2] = pixel.dx;
      _coordinates[count * 2 + 1] = pixel.dy;
      final shade = 1 - .28 * math.sin(fold.angle(point));
      final grey = (255 * shade).round();
      _colors[count] = Color.fromARGB(255, grey, grey, grey).toARGB32();
      if (showThrough) {
        _paperColors[count] = Color.fromARGB(
          218,
          (248 * shade).round(),
          (245 * shade).round(),
          (236 * shade).round(),
        ).toARGB32();
      }
      count++;
    }
    if (count == 0) return;
    final positions = Float32List.sublistView(_positions, 0, count * 2);
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      positions,
      textureCoordinates: Float32List.sublistView(_coordinates, 0, count * 2),
      colors: Int32List.sublistView(_colors, 0, count),
    );
    canvas.drawVertices(
      vertices,
      BlendMode.modulate,
      _paint
        ..shader = texture.texture
        ..colorFilter = texture.filter
        ..invertColors = texture.invertColors,
    );
    vertices.dispose();
    _paint
      ..shader = null
      ..colorFilter = null
      ..invertColors = false;
    if (showThrough) {
      final paper = ui.Vertices.raw(
        ui.VertexMode.triangles,
        positions,
        colors: Int32List.sublistView(_paperColors, 0, count),
      );
      canvas.drawVertices(paper, BlendMode.dst, _paint);
      paper.dispose();
    }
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
