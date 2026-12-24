part of 'design.dart';

class _RouteLine {
  const _RouteLine(
    this.source,
    this.field,
    this.target,
    this.key,
    this.wire,
    this.mid,
  );
  final String source, target;
  final Json field, key;
  final RelationshipWire wire;
  final Offset mid;
}

/// Walk the open horizontal and vertical corridors between cards. Prefer
/// the direct lane and only build the detour graph for obstructed wires.
List<Offset> routeRelationship(
  Offset start,
  Offset end,
  double lane,
  Iterable<Rect> cards,
) {
  final blocks = cards.map((r) => r.inflate(6)).toList();
  bool clear(Offset a, Offset b) =>
      !blocks.any((r) => r.overlaps(Rect.fromPoints(a, b).inflate(.1)));
  final sign = (lane - start.dx).sign;
  final a = start.translate(12 * sign, 0), b = end.translate(12 * sign, 0);
  final p = Offset(lane, a.dy), q = Offset(lane, b.dy);
  if (clear(a, p) && clear(p, q) && clear(q, b)) return [start, p, q, end];
  final xs = {
    a.dx,
    b.dx,
    lane,
    for (final r in blocks) r.left - 4,
    for (final r in blocks) r.right + 4,
  }.toList()..sort();
  final ys = {
    a.dy,
    b.dy,
    for (final r in blocks) r.top - 4,
    for (final r in blocks) r.bottom + 4,
  }.toList()..sort();
  final from = <Offset, Offset>{a: a};
  final queue = [a];
  for (var i = 0; i < queue.length && !from.containsKey(b); i++) {
    final here = queue[i];
    final x = xs.indexOf(here.dx), y = ys.indexOf(here.dy);
    for (final next in [
      if (x > 0) Offset(xs[x - 1], here.dy),
      if (x + 1 < xs.length) Offset(xs[x + 1], here.dy),
      if (y > 0) Offset(here.dx, ys[y - 1]),
      if (y + 1 < ys.length) Offset(here.dx, ys[y + 1]),
    ]) {
      if (from.containsKey(next) || !clear(here, next)) continue;
      from[next] = here;
      queue.add(next);
    }
  }
  if (!from.containsKey(b)) return [start, p, q, end];
  final result = [end, b];
  for (var v = b; v != a;) {
    v = from[v]!;
    final last = result.last;
    final prev = result[result.length - 2];
    if ((prev.dx == last.dx && last.dx == v.dx) ||
        (prev.dy == last.dy && last.dy == v.dy)) {
      result.removeLast();
    }
    result.add(v);
  }
  return [...result, start].reversed.toList();
}

extension _Links on DesignerState {
  Iterable<_RouteLine> allLinks() sync* {
    final models = {for (final id in ids) id: fields(id)};
    final rects = {for (final id in ids) id: bounds(id)};
    final lanes = <String, int>{};
    for (final table in models.entries) {
      final id = table.key;
      for (final (index, field) in table.value.indexed) {
        final Json? ref = field['ref'];
        if (ref == null) continue;
        final other = _referenceId(models.keys, ref['table']);
        if (other == null) continue;
        final list = models[other]!;
        final targetKey = _referenceId(
          list.map((v) => v['id'] as String),
          ref['field'],
        );
        if (targetKey == null) continue;
        final j = list.indexWhere((f) => f['id'] == targetKey);
        if (j < 0) continue;
        final a = rects[id]!, b = rects[other]!;
        final right =
            a.center.dx > b.center.dx ||
            (a.center.dx == b.center.dx && id.compareTo(other) >= 0);
        final sign = right ? 1.0 : -1.0;
        double y(Rect rect, int i) => math.min(
          rect.bottom - 18,
          rect.top + headerHeight + 3 + (i + .5) * fieldHeight,
        );
        final start = Offset(right ? a.right : a.left, y(a, index));
        final end = Offset(right ? b.right : b.left, y(b, j));
        final key = '$id/$other';
        final lane = lanes[key] ?? 0;
        lanes[key] = lane + 1;
        var x =
            (right ? math.max(start.dx, end.dx) : math.min(start.dx, end.dx)) +
            sign * (25 + lane * 24);
        final low = math.min(start.dy, end.dy),
            high = math.max(start.dy, end.dy);
        for (final rect in rects.values) {
          if (rect.top > high || rect.bottom < low || rect == a || rect == b) {
            continue;
          }
          if (x > rect.left - 14 && x < rect.right + 14) {
            x = right ? rect.right + 24 : rect.left - 24;
          }
        }
        final draft = proposedLink(id, field);
        final points = routeRelationship(start, end, x, rects.values);
        final longest = Iterable.generate(points.length - 1, (k) => k).reduce(
          (i, j) =>
              (points[i + 1] - points[i]).distanceSquared >
                  (points[j + 1] - points[j]).distanceSquared
              ? i
              : j,
        );
        yield _RouteLine(
          id,
          field,
          other,
          list[j],
          RelationshipWire(
            id: '$id:${field["id"]}',
            points: points,
            isDraft: draft,
          ),
          (points[longest] + points[longest + 1]) / 2,
        );
      }
    }
  }

  List<_RouteLine> routes(Rect area) {
    final version =
        '$width:$headerHeight:$fieldHeight:${track.ticket.edit}:$expanded';
    if (routeKey != version) {
      _lines = allLinks().toList();
      routeKey = version;
    }
    return _lines
        .where(
          (l) => l.wire.points
              .map((p) => Rect.fromCircle(center: p, radius: 24))
              .reduce((a, b) => a.expandToInclude(b))
              .overlaps(area),
        )
        .toList();
  }

  void inspectWire(Offset point, List<_RouteLine> lines) {
    _RouteLine? closest;
    var distance = 16.0 / zoom;
    for (final line in lines) {
      final points = line.wire.points;
      for (var i = 1; i < points.length; i++) {
        final a = points[i - 1], b = points[i];
        final near = Offset(
          point.dx.clamp(math.min(a.dx, b.dx), math.max(a.dx, b.dx)),
          point.dy.clamp(math.min(a.dy, b.dy), math.max(a.dy, b.dy)),
        );
        if ((near - point).distance < distance) {
          distance = (near - point).distance;
          closest = line;
        }
      }
    }
    if (closest != null && moving == null) {
      readLink(closest);
    } else {
      repaint(() => moving = null);
    }
  }

  void readLink(_RouteLine line) {
    final link = connectionFor(line.source, line.field['id']);
    if (link == null ||
        link.target != line.target ||
        link.key != line.key['id'] ||
        link.columnName != line.field['name'] ||
        link.keyName != line.key['name'] ||
        link.draft != line.wire.isDraft) {
      connectionUnavailable();
      return;
    }
    inspectConnection(link);
  }
}
