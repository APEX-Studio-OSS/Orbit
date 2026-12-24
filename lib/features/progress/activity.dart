import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;

import '../../domain/models.dart';
import '../../ui/controls.dart';
import '../../ui/orbit_icons.dart';
import '../../ui/orbit_controls.dart';

DateTime _day(DateTime date, [int shift = 0]) =>
    DateTime(date.year, date.month, date.day + shift);

class ActivitySummary {
  final Map<String, int> counts;
  final DateTime today;
  ActivitySummary(this.counts, DateTime date) : today = _day(date);
  late final int total = counts.values.fold(0, (n, v) => n + v);
  late final int activeDays = counts.values.where((n) => n > 0).length;
  int count(DateTime d) => counts[dateKey(d)] ?? 0;
  late final int streak = _current();
  int _current() {
    var day = count(today) > 0 ? today : _day(today, -1);
    var length = 0;
    while (count(day) > 0) {
      length++;
      day = _day(day, -1);
    }
    return length;
  }

  late final int longest = _longest();
  int _longest() {
    // Process every recorded local calendar key, including dates outside
    // the visible chart. Day successors do not depend on elapsed hours.
    final keys = counts.keys.where((k) => counts[k]! > 0).toList()..sort();
    var best = 0, run = 0;
    String? expected;
    for (final key in keys) {
      run = key == expected ? run + 1 : 1;
      best = math.max(run, best);
      expected = dateKey(_day(DateTime.parse(key), 1));
    }
    return best;
  }

  late final cells = calendarCells(today, weeks: 52);
  DateTime get start => cells.first!;
  DateTime? dayAt(int col, int row) => cells[row * 52 + col];
  late final weeks = List.generate(52, (col) {
    var sum = 0;
    for (var row = 0; row < 7; row++) {
      final day = dayAt(col, row);
      if (day != null) sum += count(day);
    }
    return sum;
  });
  int column(DateTime d) =>
      DateTime.utc(
        d.year,
        d.month,
        d.day,
      ).difference(DateTime.utc(start.year, start.month, start.day)).inDays ~/
      7;
  String describe(
    DateTime date,
    bool weekly, {
    MaterialLocalizations labels = const DefaultMaterialLocalizations(),
    bool spoken = false,
  }) {
    final index = column(date);
    final first = weekly ? dayAt(index, 0)! : date;
    final last = weekly ? dayAt(index, 6) ?? today : date;
    final n = weekly ? weeks[index] : count(date);
    String format(DateTime d) => spoken
        ? labels.formatFullDate(d)
        : d.year == today.year
        ? labels.formatShortMonthDay(d)
        : labels.formatShortDate(d);
    final range = first == last
        ? format(first)
        : '${format(first)} – ${format(last)}';
    return '$range · ${labels.formatDecimal(n)} ${n == 1 ? "attempt" : "attempts"}';
  }
}

class ActivityCard extends StatefulWidget {
  const ActivityCard(this.counts, {super.key, this.clock});
  final DateTime Function()? clock;
  final Map<String, int> counts;
  @override
  State<ActivityCard> createState() => _ActivityCardState();
}

class _ActivityCardState extends State<ActivityCard>
    with WidgetsBindingObserver {
  final scroll = ScrollController(keepScrollOffset: false);
  bool weekly = false, focused = false;
  double? lastAxis;

  // A boundary week can contain two months. Collect actual visible days
  // before measuring, including the partial week at the newest edge.
  Widget monthAxis(
    ActivitySummary stats,
    MaterialLocalizations labels,
    TextStyle style,
    double right,
    int count,
  ) {
    final left = right - count * 12;
    final spans = <DateTime, (double, double)>{};
    for (int col = 0; col < 52; col++) {
      final x = col * 12.0;
      if (x + 12 <= left + .01 || x >= right - .01) continue;
      for (int row = 0; row < 7; row++) {
        final day = stats.dayAt(col, row);
        if (day == null) continue;
        final month = DateTime(day.year, day.month);
        spans[month] = (spans[month]?.$1 ?? x, x + 12);
      }
    }
    final children = <Widget>[];
    final direction = Directionality.of(context);
    var end = right;
    for (final entry in spans.entries.toList().reversed) {
      final month = entry.key;
      final text = labels
          .formatMonthYear(month)
          .replaceAll(labels.formatYear(month), '')
          .trim()
          .characters
          .take(3)
          .toString();
      final measure = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: direction,
        maxLines: 1,
      )..layout();
      final width = measure.width.ceilToDouble();
      measure.dispose();
      if (width > end - left) continue;
      final (start, stop) = entry.value;
      // Allow the newest label to borrow space to the left; never slide
      // an older month away from its weeks just to squeeze in a label.
      final x = math.min(math.max(start, left), end - width);
      if (x >= stop || children.isNotEmpty && x < start - .01) continue;
      children.add(
        Positioned(
          left: x,
          width: width,
          child: Text(
            text,
            style: style,
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            textDirection: direction,
          ),
        ),
      );
      end = x - 5;
    }
    return Stack(children: children);
  }

  void snapWeeks() {
    if (!mounted ||
        !scroll.hasClients ||
        scroll.position.isScrollingNotifier.value) {
      return;
    }
    final pitch = 12.0 * scale;
    final target = ((scroll.offset / pitch).round() * pitch)
        .clamp(0.0, scroll.position.maxScrollExtent)
        .toDouble();
    if ((target - scroll.offset).abs() < .05) return;
    if (still(context)) {
      scroll.jumpTo(target);
    } else {
      scroll.animateTo(
        target,
        duration: OrbitMotion.press(context),
        curve: Curves.easeOut,
      );
    }
  }

  double get scale => (MediaQuery.textScalerOf(context).scale(10) / 10)
      .clamp(1.0, 2.4)
      .toDouble();
  Timer? timer;
  DateTime? selected;
  late ActivitySummary summary = ActivitySummary(
    widget.counts,
    (widget.clock ?? DateTime.now)(),
  );
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    rollover();
  }

  @override
  void dispose() {
    timer?.cancel();
    scroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void rollover() {
    timer?.cancel();
    final now = (widget.clock ?? DateTime.now)();
    timer = Timer(_day(now, 1).difference(now), () {
      if (mounted) {
        setState(() => selected = null);
        rollover();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      rollover();
      setState(() {});
    }
  }

  void choose(DateTime day, {bool reveal = false}) {
    if (day.isBefore(summary.start) || day.isAfter(summary.today)) return;
    setState(() => selected = day);
    if (!reveal || !scroll.hasClients) return;
    final position = scroll.position;
    final x = (51 - summary.column(day)) * 12.0 * scale;
    final offset = (x - position.viewportDimension / 2 + 6 * scale)
        .clamp(0.0, position.maxScrollExtent)
        .toDouble();
    if (still(context)) {
      scroll.jumpTo(offset);
    } else {
      scroll.animateTo(
        offset,
        duration: OrbitMotion.toolbar(context),
        curve: Curves.easeOut,
      );
    }
  }

  Widget period() => SizedBox(
    width: MediaQuery.textScalerOf(context).scale(14) * 10.15,
    child: OrbitPair(
      compact: true,
      first: 'Daily',
      second: 'Weekly',
      secondActive: weekly,
      onChanged: (value) => setState(() => weekly = value),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final now = _day((widget.clock ?? DateTime.now)());
    if (now != summary.today || widget.counts != summary.counts) {
      summary = ActivitySummary(widget.counts, now);
      if (selected?.isBefore(summary.start) == true ||
          selected?.isAfter(summary.today) == true) {
        selected = null;
      }
    }
    final stats = summary;
    final labels = MaterialLocalizations.of(context);
    final small = TextStyle(fontSize: 12, color: muted(context), height: 1.3);
    final levels = dark(context)
        ? [
            const Color(0xff405568),
            const Color(0xff205e7d),
            const Color(0xff0d709a),
            const Color(0xff24aada),
            const Color(0xff97e0ff),
          ]
        : [
            const Color(0xffd6e1ea),
            const Color(0xff91d5f5),
            const Color(0xff54bcec),
            const Color(0xff1889c8),
            const Color(0xff045e95),
          ];

    final date = selected ?? stats.today;
    final col = stats.column(date);
    final previous = weekly
        ? (col > 0 ? stats.dayAt(col - 1, 0) : null)
        : date == stats.start
        ? null
        : _day(date, -1);
    final next = weekly
        ? (col < 51 ? stats.dayAt(col + 1, 0) : null)
        : date == stats.today
        ? null
        : _day(date, 1);
    String spoken(DateTime day) =>
        stats.describe(day, weekly, labels: labels, spoken: true);

    // Paint remains one cheap layer. Individual semantic regions are built
    // only when assistive technology requests them.
    List<CustomPainterSemantics> cellLabels(Size size) => [
      for (int x = 0; x < 52; x++)
        for (int y = 0; y < (weekly ? 1 : 7); y++)
          if (stats.dayAt(x, y) case final DateTime day)
            CustomPainterSemantics(
              rect: Rect.fromLTWH(x * 12.0, y * 12.0, 12, weekly ? 84 : 12),
              properties: SemanticsProperties(
                textDirection: TextDirection.ltr,
                label: spoken(day),
                button: true,
                selected: weekly ? col == x : day == date,
                onTap: () => choose(day, reveal: true),
              ),
            ),
    ];

    Future<void> pickDate() async {
      final value = await showDatePicker(
        context: context,
        initialDate: date,
        firstDate: stats.start,
        lastDate: stats.today,
        helpText: 'Choose Activity Date',
      );
      if (mounted && value != null) choose(value, reveal: true);
    }

    void point(Offset p) {
      final x = (p.dx / 12).floor(), y = (p.dy / 12).floor();
      if (x < 0 || x >= 52 || y < 0 || y >= 7) return;
      final day = stats.dayAt(x, weekly ? 0 : y);
      if (day != null && (!weekly || x != col)) choose(day);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Totals(stats),
        const SizedBox(height: 16),
        Divider(height: 1, color: line(context)),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              header: true,
              child: const Text('Activity', style: strong),
            ),
            period(),
          ],
        ),
        const SizedBox(height: 12),
        Semantics(
          container: true,
          explicitChildNodes: true,
          slider: true,
          focusable: true,
          focused: focused,
          label: weekly ? 'Weekly Activity' : 'Daily Activity',
          value: spoken(date),
          decreasedValue: previous == null ? null : spoken(previous),
          increasedValue: next == null ? null : spoken(next),
          onDecrease: previous == null
              ? null
              : () => choose(previous, reveal: true),
          onIncrease: next == null ? null : () => choose(next, reveal: true),
          child: Focus(
            onFocusChange: (value) {
              if (mounted) setState(() => focused = value);
            },
            onKeyEvent: (_, event) {
              if (event is KeyUpEvent) return KeyEventResult.ignored;
              final key = event.logicalKey;
              if (key == LogicalKeyboardKey.arrowLeft ||
                  key == LogicalKeyboardKey.arrowDown) {
                if (previous != null) choose(previous, reveal: true);
              } else if (key == LogicalKeyboardKey.arrowRight ||
                  key == LogicalKeyboardKey.arrowUp) {
                if (next != null) choose(next, reveal: true);
              } else {
                return KeyEventResult.ignored;
              }
              return KeyEventResult.handled;
            },
            child: ExcludeFocus(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 4),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: focused ? linkColor(context) : Colors.transparent,
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Directionality(
                  // The painted week axis increases from left to right.
                  textDirection: TextDirection.ltr,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 30 * scale,
                        child: weekly
                            ? null
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final index in [1, 2, 3, 4, 5, 6, 0])
                                    SizedBox(
                                      height: 12 * scale,
                                      child:
                                          index == 1 || index == 3 || index == 5
                                          ? Text(
                                              Localizations.localeOf(
                                                        context,
                                                      ).languageCode ==
                                                      'en'
                                                  ? const {
                                                      1: 'Mon',
                                                      3: 'Wed',
                                                      5: 'Fri',
                                                    }[index]!
                                                  : labels
                                                        .narrowWeekdays[index],
                                              style: small.copyWith(
                                                fontSize: 10 * scale,
                                                height: 1.1,
                                              ),
                                              textScaler: TextScaler.noScaling,
                                            )
                                          : null,
                                    ),
                                ],
                              ),
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, axis) {
                            final pitch = 12.0 * scale;
                            final count = (axis.maxWidth / pitch).floor().clamp(
                              1,
                              52,
                            );
                            final visible = count * pitch;
                            if (lastAxis != visible) {
                              lastAxis = visible;
                              WidgetsBinding.instance.addPostFrameCallback(
                                (_) => snapWeeks(),
                              );
                            }
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: SizedBox(
                                width: visible,
                                child: NotificationListener<ScrollEndNotification>(
                                  onNotification: (_) {
                                    WidgetsBinding.instance
                                        .addPostFrameCallback(
                                          (_) => snapWeeks(),
                                        );
                                    return false;
                                  },
                                  child: SingleChildScrollView(
                                    reverse: true,
                                    controller: scroll,
                                    scrollDirection: Axis.horizontal,
                                    child: SizedBox(
                                      width: 624 * scale,
                                      height: 109 * scale,
                                      child: FittedBox(
                                        child: Column(
                                          children: [
                                            GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTapUp: (p) =>
                                                  point(p.localPosition),
                                              child: OrbitSwap(
                                                identity: (weekly, date),
                                                child: CustomPaint(
                                                  size: const Size(624, 84),
                                                  painter: weekly
                                                      ? _Weekly(
                                                          stats.weeks,
                                                          col,
                                                          linkColor(context),
                                                          line(context),
                                                          cellLabels,
                                                        )
                                                      : _Heatmap(
                                                          stats,
                                                          levels,
                                                          Theme.of(context)
                                                              .colorScheme
                                                              .onSurface,
                                                          date,
                                                          cellLabels,
                                                        ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 5),
                                            SizedBox(
                                              width: 624,
                                              height: 20,
                                              child: ListenableBuilder(
                                                listenable: scroll,
                                                builder: (context, _) =>
                                                    monthAxis(
                                                      stats,
                                                      labels,
                                                      small.copyWith(
                                                        height: 1.2,
                                                      ),
                                                      624 -
                                                          (scroll.hasClients
                                                                  ? scroll
                                                                        .offset
                                                                  : 0) /
                                                              scale,
                                                      count,
                                                    ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        IndexedStack(
          index: weekly ? 1 : 0,
          sizing: StackFit.passthrough,
          alignment: AlignmentDirectional.centerStart,
          children: [
            for (final weeks in [false, true])
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Tooltip(
                    message: 'Choose Activity Date',
                    child: TextButton.icon(
                      onPressed: pickDate,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        foregroundColor: Theme.of(
                          context,
                        ).colorScheme.onSurface,
                      ),
                      icon: OrbitIcon(
                        OrbitGlyph.calendar,
                        size: 17,
                        color: linkColor(context),
                      ),
                      label: OrbitSwap(
                        identity: (date, weeks),
                        child: Text(
                          stats.describe(date, weeks, labels: labels),
                          style: strong.copyWith(fontSize: 13),
                        ),
                      ),
                    ).responsive(),
                  ),
                  if (!weeks)
                    Semantics(
                      label: 'Activity from fewer to more attempts',
                      excludeSemantics: true,
                      child: Wrap(
                        spacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('Less', style: small),
                          for (final color in levels)
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          Text('More', style: small),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals(this.stats);
  final ActivitySummary stats;

  @override
  Widget build(BuildContext context) {
    final labels = MaterialLocalizations.of(context);
    final entries = [
      (labels.formatDecimal(stats.total), 'Attempts', 'Attempts'),
      (labels.formatDecimal(stats.activeDays), 'Active Days', 'Active Days'),
      (labels.formatDecimal(stats.streak), 'Streak', 'Current Streak'),
      (labels.formatDecimal(stats.longest), 'Best Streak', 'Longest Streak'),
    ];
    final value = strong.copyWith(
      fontSize: 21,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final label = TextStyle(fontSize: 12, height: 1.25, color: muted(context));
    double width(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final size = painter.width.ceilToDouble();
      painter.dispose();
      return size;
    }

    final needed = entries
        .map((e) => math.max(width(e.$1, value), width(e.$2, label)) + 4)
        .reduce(math.max);
    return LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth >= needed * 4
            ? 4
            : box.maxWidth >= needed * 2
            ? 2
            : 1;
        return Wrap(
          runSpacing: 12,
          children: [
            for (final item in entries)
              SizedBox(
                width: box.maxWidth / columns,
                child: Semantics(
                  container: true,
                  excludeSemantics: true,
                  label: item.$3,
                  value: item.$3.toLowerCase().endsWith('streak')
                      ? '${item.$1} ${item.$1 == labels.formatDecimal(1) ? "day" : "days"}'
                      : item.$1,
                  child: Column(
                    children: [
                      OrbitSwap(
                        identity: item.$1,
                        child: Text(
                          item.$1,
                          style: value,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(item.$2, style: label, textAlign: TextAlign.center),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Weekly extends CustomPainter {
  const _Weekly(
    this.totals,
    this.selected,
    this.blue,
    this.line,
    this.semanticsBuilder,
  );
  @override
  final SemanticsBuilderCallback semanticsBuilder;
  final List<int> totals;
  final int selected;
  final Color blue, line;
  @override
  void paint(Canvas canvas, Size size) {
    final peak = math.max(1, totals.reduce(math.max));
    final pen = Paint()..color = line;
    for (var i = 1; i <= 3; i++) {
      final y = i * 27.0;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), pen);
    }
    for (final (i, n) in totals.indexed) {
      final height = n == 0 ? 0.0 : math.max(2.0, 81.0 * n / peak);
      final x = i * 12.0 + 1;
      if (n > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, 81 - height, 10, height),
            const Radius.circular(2),
          ),
          pen..color = blue.withValues(alpha: i == selected ? 1 : .78),
        );
      }
      if (i == selected) {
        canvas.drawRect(Rect.fromLTWH(x, 82, 10, 2), pen..color = blue);
      }
    }
  }

  @override
  bool shouldRepaint(_Weekly old) =>
      totals != old.totals ||
      selected != old.selected ||
      blue != old.blue ||
      line != old.line;
}

class _Heatmap extends CustomPainter {
  const _Heatmap(
    this.stats,
    this.colors,
    this.outline,
    this.selected,
    this.semanticsBuilder,
  );
  @override
  final SemanticsBuilderCallback semanticsBuilder;
  static const pitch = 12.0;
  final ActivitySummary stats;
  final List<Color> colors;
  final Color outline;
  final DateTime selected;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint(),
        pen = Paint()
          ..style = PaintingStyle.stroke
          ..color = outline;
    for (var i = 0; i < stats.cells.length; i++) {
      final day = stats.dayAt(i ~/ 7, i % 7);
      if (day == null) continue;
      final n = stats.count(day);
      ink.color =
          colors[n == 0
              ? 0
              : n < 3
              ? 1
              : n < 6
              ? 2
              : n < 10
              ? 3
              : 4];
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(i ~/ 7 * pitch + 1.25, i % 7 * pitch + 1.25, 9.5, 9.5),
        const Radius.circular(2.1),
      );
      canvas.drawRRect(rect, ink);
      if (day == selected) {
        canvas.drawRRect(rect.inflate(.2), pen..strokeWidth = 1.7);
        canvas.drawRRect(
          rect.deflate(1.1),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = colors.first,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Heatmap old) =>
      old.selected != selected ||
      old.stats.today != stats.today ||
      old.stats.counts != stats.counts ||
      old.outline != outline ||
      old.colors.first != colors.first;
}
