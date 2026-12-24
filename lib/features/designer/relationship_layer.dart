import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Calculate routes only when anchors or card bounds change. Coordinates
/// are local to the same scene as the cards, from child to parent. Include
/// both ports. Waypoints should pass through free space between cards.
@immutable
class RelationshipWire {
  RelationshipWire({
    required this.id,
    required Iterable<Offset> points,
    this.isDraft = false,
    this.isSelected = false,
  }) : points = List.unmodifiable(points);

  final String id;
  final List<Offset> points;
  final bool isDraft;
  final bool isSelected;
}

/// Keep the normal badge in place until its hit box would be clipped. The
/// camera and the wire remain in scene coordinates, including during a nudge.
Offset visibleRelationshipHandle({
  required List<Offset> points,
  required Offset preferred,
  required Rect viewport,
  required Iterable<Rect> obstacles,
}) {
  const half = 24.0;
  final safe = viewport.deflate(half);
  if (safe.isEmpty || safe.contains(preferred)) return preferred;

  // Intersect each horizontal or vertical run with the usable map, then
  // subtract spans that would put the control over a card or another handle.
  var longest = -1.0;
  var result = preferred;
  final blocked = obstacles.map((r) => r.inflate(half)).toList();
  for (var i = 1; i < points.length; i++) {
    final a = points[i - 1], b = points[i];
    final vertical = a.dx == b.dx;
    final axis = vertical ? a.dx : a.dy;
    if (vertical
        ? axis < safe.left || axis > safe.right
        : axis < safe.top || axis > safe.bottom) {
      continue;
    }
    final segment = Rect.fromPoints(a, b).intersect(safe);
    final lo = vertical ? segment.top : segment.left;
    final hi = vertical ? segment.bottom : segment.right;
    if (hi <= lo) continue;
    var spans = [(lo, hi)];
    for (final rect in blocked) {
      if (vertical
          ? axis <= rect.left || axis >= rect.right
          : axis <= rect.top || axis >= rect.bottom) {
        continue;
      }
      final start = vertical ? rect.top : rect.left;
      final end = vertical ? rect.bottom : rect.right;
      spans = [
        for (final (from, to) in spans) ...[
          if (from < start) (from, math.min(start, to)),
          if (end < to) (math.max(end, from), to),
        ],
      ];
    }
    for (final (from, to) in spans) {
      if (to - from <= longest) continue;
      longest = to - from;
      final middle = (from + to) / 2;
      result = vertical ? Offset(axis, middle) : Offset(middle, axis);
    }
  }
  // A deliberate pan can hide the entire wire. Never pin it to an edge.
  return result;
}

/// Decorative only. Keep named, focusable port buttons on the cards. Place
/// the painter behind the cards under IgnorePointer and a RepaintBoundary.
/// Reuse an immutable wire list across rebuilds. Supply visible wires only.
/// A draft has a dashed line and an open start. A solid dot means committed.
class RelationshipLayer extends CustomPainter {
  const RelationshipLayer({
    required this.wires,
    required this.color,
    required this.highlight,
    required this.surface,
    this.zoom = 1,
  });

  final List<RelationshipWire> wires;
  final Color color;
  final Color highlight;
  final Color surface;
  final double zoom;

  static Path _smooth(List<Offset> points, double radius) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length - 1; i++) {
      final p = points[i];
      final incoming = points[i - 1] - p;
      final outgoing = points[i + 1] - p;
      final a = incoming.distance;
      final b = outgoing.distance;
      if (a < .01 || b < .01) continue;
      final cut = math.min(radius, .45 * math.min(a, b));
      final from = p + incoming * (cut / a);
      final to = p + outgoing * (cut / b);
      path
        ..lineTo(from.dx, from.dy)
        ..quadraticBezierTo(p.dx, p.dy, to.dx, to.dy);
    }
    return path..lineTo(points.last.dx, points.last.dy);
  }

  static void _draft(Canvas canvas, Path path, Paint pen, double unit) {
    for (final metric in path.computeMetrics()) {
      if (!metric.length.isFinite) continue;
      // Bound path extraction even for an unusually large diagram.
      final step = math.max(10 * unit, metric.length / 180);
      for (var d = 0.0; d < metric.length; d += step) {
        canvas.drawPath(
          metric.extractPath(d, math.min(metric.length, d + .56 * step)),
          pen,
        );
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (wires.isEmpty || size.isEmpty) return;
    final unit = zoom.isFinite ? 1.0 / zoom.clamp(.18, 2.5) : 1.0;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint();
    final visible = (Offset.zero & size).inflate(12 * unit);
    // Paint selection last so crossings stay legible.
    for (final selected in const [false, true]) {
      for (final wire in wires) {
        if (wire.isSelected != selected) continue;
        final p = wire.points;
        if (p.length < 2 || p.any((value) => !value.isFinite)) continue;
        final line = _smooth(p, 10 * unit);
        if (!visible.overlaps(line.getBounds().inflate(4 * unit))) continue;
        final ink = selected || wire.isDraft ? highlight : color;
        pen
          ..strokeWidth = (selected ? 2.5 : 1.75) * unit
          ..color = ink;
        if (wire.isDraft) {
          _draft(canvas, line, pen, unit);
        } else {
          canvas.drawPath(line, pen);
        }
        canvas.drawCircle(
          p.first,
          3.5 * unit,
          fill..color = wire.isDraft ? surface : ink,
        );
        canvas.drawCircle(p.first, 3.5 * unit, pen);
        final last = p.last - p[p.length - 2];
        if (last.distance < 1) continue;
        final direction = last / last.distance;
        final side = Offset(-direction.dy, direction.dx);
        final tip = p.last - direction * (2 * unit);
        final base = tip - direction * (6 * unit);
        canvas.drawLine(base + side * (3.8 * unit), tip, pen);
        canvas.drawLine(base - side * (3.8 * unit), tip, pen);
      }
    }
  }

  @override
  bool shouldRepaint(RelationshipLayer oldDelegate) =>
      oldDelegate.wires != wires ||
      oldDelegate.color != color ||
      oldDelegate.highlight != highlight ||
      oldDelegate.surface != surface ||
      oldDelegate.zoom != zoom;
}
