import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Column metrics use schema and a few visible, immutable values. The active
/// text controller is deliberately excluded so the caret cannot resize cells.
class OrbitGridColumn {
  const OrbitGridColumn(
    this.name,
    this.sample, {
    this.type = '',
    this.marks = 0,
    this.keyField = false,
  });
  final String name, type;
  final int marks;
  final bool keyField;
  final Iterable<String> sample;

  static String compactType(String type) => switch (type) {
    'INTEGER' => 'Integer',
    'TEXT' => 'Text',
    'REAL' => 'Real',
    'NUMERIC' => 'Numeric',
    _ => type,
  };
}

class OrbitGridGeometry {
  OrbitGridGeometry._(this.widths, this.starts);
  final List<double> widths, starts;
  double get total => starts.last;

  int at(double point) {
    int low = 0, high = widths.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (starts[mid + 1] <= point) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  double settle(double offset, double viewport) {
    final i = at(offset);
    if (i == widths.length || widths[i] > viewport) return offset;
    final end = starts[i + 1];
    final maxOffset = math.max(0.0, total - viewport);
    if (offset > 0 &&
        offset >= maxOffset - math.min(viewport * .5, widths.last * .85)) {
      return maxOffset;
    }
    return (offset - starts[i] <= end - offset ? starts[i] : end)
        .clamp(0.0, maxOffset)
        .toDouble();
  }

  factory OrbitGridGeometry.measure(
    BuildContext context,
    double available,
    List<OrbitGridColumn> columns,
  ) {
    final scaler = MediaQuery.textScalerOf(context);
    final em = scaler.scale(14);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: scaler,
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    );
    final base = DefaultTextStyle.of(context).style;
    double measure(String text, {double size = 14, bool bold = false}) {
      painter.text = TextSpan(
        text: text.characters.take(48).toString(),
        style: base.copyWith(
          fontSize: size,
          fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
        ),
      );
      painter.layout();
      return painter.width.ceilToDouble();
    }

    final minimum = <double>[], preferred = <double>[], weights = <double>[];
    for (final col in columns) {
      final numeric =
          col.type == 'INTEGER' || col.type == 'REAL' || col.type == 'NUMERIC';
      final compact = numeric && col.keyField;
      final title = measure(col.name, bold: true) + 16;
      final meta =
          measure(OrbitGridColumn.compactType(col.type), size: 12) +
          16 +
          (col.keyField ? 18 : 0);
      var sample = 0.0;
      for (final value in col.sample.take(8)) {
        sample = math.max(sample, measure(value) + 16);
      }
      final baseWidth = math.max(
        54.0,
        em *
            (compact
                ? 3.7
                : numeric
                ? 4.35
                : 5.2),
      );
      final cap = math.max(
        baseWidth,
        math.min(21 * em, math.max(available * .88, em * 8)),
      );
      final readable = math.min(
        cap,
        math.max(baseWidth, math.max(title, meta)),
      );
      final ideal = math.min(
        cap,
        math.max(
          readable,
          math.max(
            sample,
            measure(col.type, size: 12) +
                16 +
                (col.marks > 0 ? 14 : 0) +
                (col.marks == 0 ? 0 : 3),
          ),
        ),
      );
      minimum.add(math.max(readable, math.min(ideal, sample * .72)));
      preferred.add(ideal);
      weights.add(
        compact
            ? .22
            : numeric
            ? .55
            : 1.0,
      );
    }
    painter.dispose();
    double sum(List<double> v) => v.fold(0.0, (a, b) => a + b);
    final min = sum(minimum), pref = sum(preferred), weight = sum(weights);
    final fraction = pref > min
        ? ((available - min) / (pref - min)).clamp(0.0, 1.0)
        : 1.0;
    final surplus = math.max(0.0, available - pref);
    final widths = <double>[], starts = <double>[0];
    for (int i = 0; i < columns.length; i++) {
      final w =
          minimum[i] +
          (preferred[i] - minimum[i]) * fraction +
          surplus * weights[i] / weight;
      final end = i == columns.length - 1 && min <= available
          ? available
          : starts.last + w;
      widths.add(end - starts.last);
      starts.add(end);
    }
    return OrbitGridGeometry._(widths, starts);
  }
}
