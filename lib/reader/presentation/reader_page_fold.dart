import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Geometry in sheet coordinates, with the binding at x = 0.
class ReaderPageFold {
  ReaderPageFold({
    required this.size,
    required double grabY,
    required double progress,
    required double dragY,
  }) : lift = math.sin(math.pi * progress) {
    final width = size.width;
    final height = size.height;
    final grab = Offset(width, grabY);
    var corner = Offset(width * (1 - 2 * progress), grabY + dragY);
    // The two ends of the binding limit how far the grabbed edge can reach.
    for (var pass = 0; pass < 3; pass++) {
      for (final hinge in [Offset.zero, Offset(0, height)]) {
        final reach = (grab - hinge).distance;
        final displacement = corner - hinge;
        if (displacement.distance > reach) {
          corner = hinge + displacement * (reach / displacement.distance);
        }
      }
    }
    final pull = grab - corner;
    final distance = pull.distance;
    normal = distance > .001 ? pull / distance : const Offset(1, 0);
    final midpoint = (grab + corner) / 2;
    final hingeClearance = math.min(
      normal.dx * midpoint.dx + normal.dy * midpoint.dy,
      normal.dx * midpoint.dx + normal.dy * (midpoint.dy - height),
    );
    radius = math.max(
      .001,
      math.min(
        hingeClearance * 2 / math.pi,
        math.min(width * .1, distance * .18) * (1 - math.pow(progress, 4)),
      ),
    );
    axis = midpoint - normal * (math.pi * radius / 2);
    _anchor = project(grab);
    _focalLength = math.max(width, height) * 1.3;
  }

  final Size size;
  final double lift;
  late final Offset normal;
  late final Offset axis;
  late final double radius;
  late final Offset _anchor;
  late final double _focalLength;

  double distance(Offset point) {
    final offset = point - axis;
    return normal.dx * offset.dx + normal.dy * offset.dy;
  }

  double angle(Offset point) => (distance(point) / radius).clamp(0, math.pi);

  Offset project(Offset point) {
    final d = distance(point);
    if (d <= 0) return point;
    final rollEnd = math.pi * radius;
    final displacement = d < rollEnd
        ? radius * math.sin(d / radius) - d
        : rollEnd - 2 * d;
    return point + normal * displacement;
  }

  double depth(Offset point) => radius * (1 - math.cos(angle(point)));

  Offset perspective(Offset point) {
    final projected = project(point);
    final rise = depth(point);
    if (rise == 0) return projected;
    // Expand along the fold. Expanding across it would move the silhouette
    // past the shared edge between the two faces.
    final tangent = Offset(-normal.dy, normal.dx);
    final offset = projected - _anchor;
    final along = offset.dx * tangent.dx + offset.dy * tangent.dy;
    return projected + tangent * (along * rise / (_focalLength - rise));
  }

  /// A strip of the original sheet cut by two lines parallel to the fold.
  List<Offset> band(double start, double end) => _clip(
    _clip(
      [
        Offset.zero,
        Offset(size.width, 0),
        size.bottomRight(Offset.zero),
        Offset(0, size.height),
      ],
      start,
      keepAbove: true,
    ),
    end,
    keepAbove: false,
  );

  List<Offset> _clip(
    List<Offset> points,
    double edge, {
    required bool keepAbove,
  }) {
    if (!edge.isFinite || points.isEmpty) return points;
    final result = <Offset>[];
    var previous = points.last;
    var previousDistance = distance(previous) - edge;
    for (final point in points) {
      final currentDistance = distance(point) - edge;
      final inside = keepAbove ? currentDistance >= 0 : currentDistance <= 0;
      final previousInside = keepAbove
          ? previousDistance >= 0
          : previousDistance <= 0;
      if (inside != previousInside) {
        result.add(
          Offset.lerp(
            previous,
            point,
            previousDistance / (previousDistance - currentDistance),
          )!,
        );
      }
      if (inside) result.add(point);
      previous = point;
      previousDistance = currentDistance;
    }
    return result;
  }

  /// Twelve curved strips and the flat verso beyond the bend.
  Iterable<Offset> triangles({required bool back}) sync* {
    const strips = 12;
    final step = math.pi * radius / (2 * strips);
    final first = back ? strips : 1;
    final last = back ? 2 * strips : strips;
    for (var i = first; i <= last; i++) {
      final start = (back ? i : i - 1) * step;
      final end = back && i == last
          ? double.infinity
          : (back ? i + 1 : i) * step;
      final polygon = band(start, end);
      for (var vertex = 1; vertex + 1 < polygon.length; vertex++) {
        yield polygon[0];
        yield polygon[vertex];
        yield polygon[vertex + 1];
      }
    }
  }
}
