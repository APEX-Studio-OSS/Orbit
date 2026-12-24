import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import '../../ui/controls.dart';
import '../../ui/grid_geometry.dart';
import '../../ui/orbit_controls.dart';

double orbitRevealOffset({
  required double start,
  required double end,
  required double offset,
  required double viewport,
  required double minimum,
  required double maximum,
}) {
  if (viewport <= 0 || end <= start || maximum < minimum) return offset;
  final proposed = start < offset || end - start >= viewport
      ? start
      : end > offset + viewport
      ? end - viewport
      : offset;
  return proposed.clamp(minimum, maximum).toDouble();
}

/// The horizontal Scrollable supplies gestures and metrics only. Its offset
/// translates the column strip exactly once. Gutter and data share one row.
class SheetViewport extends StatefulWidget {
  const SheetViewport({
    super.key,
    required this.rows,
    required this.rowId,
    required this.draftRow,
    required this.deleted,
    required this.columns,
    required this.signature,
    this.sampleKey,
    required this.initial,
    required this.onScroll,
    required this.header,
    required this.gutter,
    required this.cell,
    this.add,
    required this.active,
  });
  final int rows;
  final String signature;
  final Object? sampleKey;
  final List<OrbitGridColumn> columns;
  final String Function(int) rowId;
  final bool Function(int) draftRow, deleted;
  final List<double> initial;
  final ValueChanged<List<double>> onScroll;
  final Widget Function(int i) header, gutter;
  final Widget Function(int row, int col) cell;
  final Widget? add;
  final (int, int)? active;
  @override
  State<SheetViewport> createState() => SheetViewportState();
}

class SheetViewportState extends State<SheetViewport> {
  late final ScrollController horizontal = ScrollController(
    initialScrollOffset: widget.initial.first,
    keepScrollOffset: false,
  )..addListener(report);
  late final ScrollController vertical = ScrollController(
    initialScrollOffset: widget.initial.last,
    keepScrollOffset: false,
  )..addListener(report);
  late OrbitGridGeometry geometry;
  Object? geometryKey;
  double height = 52, gutter = 48;
  Size size = Size.zero;
  double limit = 0;
  int layoutGeneration = 0;
  double get x =>
      (horizontal.hasClients ? horizontal.offset : widget.initial.first).clamp(
        0.0,
        limit,
      );
  void report() {
    if (horizontal.hasClients &&
        vertical.hasClients &&
        vertical.position.hasContentDimensions) {
      widget.onScroll([
        x,
        vertical.offset.clamp(0.0, vertical.position.maxScrollExtent),
      ]);
    }
  }

  void pan(int direction) {
    if (!horizontal.hasClients) return;
    final i = geometry.at(x + .1);
    final index = direction > 0
        ? i + 1
        : (geometry.starts[i] < x - .5 ? i : i - 1);
    horizontal.jumpTo(
      geometry.starts[index.clamp(0, geometry.widths.length)].clamp(0.0, limit),
    );
  }

  @override
  void dispose() {
    horizontal.dispose();
    vertical.dispose();
    super.dispose();
  }

  String? arriving;
  @override
  void didUpdateWidget(SheetViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    final last = widget.rows - 1;
    if (widget.rows == oldWidget.rows + 1 && widget.draftRow(last)) {
      arriving = widget.rowId(last);
    } else if (widget.rows != oldWidget.rows) {
      arriving = null;
    }
  }

  bool snapping = false;
  bool snap(ScrollEndNotification event) {
    if (event.metrics.axis != Axis.horizontal ||
        snapping ||
        widget.active != null ||
        widget.columns.isEmpty) {
      return false;
    }
    final target = geometry.settle(event.metrics.pixels, size.width - gutter);
    final layout = layoutGeneration;
    if ((target - event.metrics.pixels).abs() < .5) return false;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted ||
          layoutGeneration != layout ||
          !horizontal.hasClients ||
          widget.active != null ||
          horizontal.position.isScrollingNotifier.value ||
          snapping) {
        return;
      }
      snapping = true;
      try {
        if (OrbitMotion.selection(context) == Duration.zero) {
          horizontal.jumpTo(target);
        } else {
          await horizontal.animateTo(
            target,
            duration: OrbitMotion.selection(context),
            curve: OrbitMotion.ease,
          );
        }
      } finally {
        snapping = false;
      }
    });
    return false;
  }

  void reveal(int row, int column) {
    if (!mounted) return;
    void adjust(
      ScrollController axis,
      double start,
      double extent,
      double gap,
    ) {
      if (!axis.hasClients || !axis.position.hasContentDimensions) return;
      final available = axis.position.viewportDimension - gap;
      final clamped = orbitRevealOffset(
        start: start,
        end: start + extent,
        offset: axis.offset,
        viewport: available,
        minimum: axis.position.minScrollExtent,
        maximum: axis.position.maxScrollExtent,
      );
      if (clamped != axis.offset) axis.jumpTo(clamped);
    }

    if (column < 0 || column >= geometry.widths.length) return;
    adjust(
      horizontal,
      geometry.starts[column],
      geometry.widths[column],
      gutter,
    );
    adjust(vertical, row * height, height, 0);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context);
      final text = scaler.scale(14);
      height = math.max(50.0, text * 2.65 + 10);
      gutter = math.max(48.0, text * 2.8);
      final available = math.max(1.0, box.maxWidth - gutter);
      final key = (
        available,
        widget.signature,
        widget.rows,
        widget.sampleKey,
        DefaultTextStyle.of(context).style,
        scaler,
        Localizations.localeOf(context),
        Directionality.of(context),
        MediaQuery.boldTextOf(context),
      );
      final changed = key != geometryKey;
      if (changed) {
        geometryKey = key;
        geometry = OrbitGridGeometry.measure(
          context,
          available,
          widget.columns,
        );
      }
      if (changed || box.biggest != size) {
        size = box.biggest;
        final epoch = ++layoutGeneration;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || epoch != layoutGeneration) return;
          if (horizontal.hasClients && horizontal.offset != x) {
            horizontal.jumpTo(x);
          }
          report();
          if (widget.active != null) {
            reveal(widget.active!.$1, widget.active!.$2);
          }
        });
      }
      limit = math.max(0.0, geometry.total - available);
      final overflow = geometry.total > available + .5;
      final head = math.min(
        math.max(52.0, text * 2.8 + 10),
        math.max(0.0, box.maxHeight * .54),
      );
      Widget band(int row) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: gutter, child: widget.gutter(row)),
          Expanded(
            child: ClipRect(
              child: ListenableBuilder(
                listenable: horizontal,
                builder: (context, _) {
                  final leading = x;
                  final first = geometry.at(leading);
                  final last = math.min(
                    widget.columns.length,
                    geometry.at(leading + available) + 1,
                  );
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      for (final i in <int>{
                        for (int index = first; index < last; index++) index,
                        if (row == widget.active?.$1 &&
                            widget.active!.$2 < widget.columns.length)
                          widget.active!.$2,
                      })
                        PositionedDirectional(
                          key: ValueKey(i),
                          start: geometry.starts[i] - leading,
                          top: 0,
                          bottom: 0,
                          width: geometry.widths[i],
                          child: row < 0
                              ? widget.header(i)
                              : widget.cell(row, i),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      );
      final reserve = overflow ? math.min(6.0, box.maxHeight) : 0.0;
      final room = math.max(0.0, box.maxHeight - reserve);
      final wanted = widget.add == null ? 0.0 : math.max(48.0, text * 1.6 + 8);
      final addHeight = widget.active == null
          ? math.min(wanted, room * .40)
          : math.min(wanted, math.max(0.0, room - head - 40));
      final gridHeight = math.min(
        math.max(0.0, room - addHeight),
        head + height * widget.rows,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: gridHeight,
            child: NotificationListener<ScrollEndNotification>(
              onNotification: snap,
              child: CallbackShortcuts(
                bindings: {
                  if (widget.active == null && overflow)
                    for (final right in [false, true])
                      SingleActivator(
                        right
                            ? LogicalKeyboardKey.arrowRight
                            : LogicalKeyboardKey.arrowLeft,
                      ): () => pan(
                        right ==
                                (Directionality.of(context) ==
                                    TextDirection.ltr)
                            ? 1
                            : -1,
                      ),
                },
                child: Scrollable(
                  controller: horizontal,
                  axisDirection: Directionality.of(context) == TextDirection.ltr
                      ? AxisDirection.right
                      : AxisDirection.left,
                  physics: const ClampingScrollPhysics(),
                  viewportBuilder: (context, offset) => LayoutBuilder(
                    builder: (context, constraints) {
                      offset.applyViewportDimension(box.maxWidth);
                      offset.applyContentDimensions(0, limit);
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Column(
                          children: [
                            if (head >= text * 1.45)
                              SizedBox(height: head, child: band(-1)),
                            Expanded(
                              child: ListView.builder(
                                // The enclosing grid owns its viewport. Inherited
                                // system insets would shift rows below the header.
                                padding: EdgeInsets.zero,
                                controller: vertical,
                                itemCount: widget.rows,
                                itemExtent: height,
                                scrollCacheExtent: ScrollCacheExtent.pixels(
                                  height,
                                ),
                                physics: const ClampingScrollPhysics(),
                                itemBuilder: (_, i) {
                                  final id = widget.rowId(i);
                                  return TweenAnimationBuilder<double>(
                                    key: ValueKey((i, id)),
                                    duration: OrbitMotion.toolbar(context),
                                    curve: OrbitMotion.ease,
                                    tween: Tween(
                                      begin: arriving == id ? .62 : 1.0,
                                      end: widget.deleted(i) ? .78 : 1.0,
                                    ),
                                    onEnd: () {
                                      if (arriving == id) arriving = null;
                                    },
                                    builder: (_, value, child) =>
                                        Opacity(opacity: value, child: child),
                                    child: band(i),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          if (overflow)
            SizedBox(
              key: const ValueKey("grid-overflow"),
              height: reserve,
              child: ListenableBuilder(
                listenable: horizontal,
                builder: (context, _) {
                  final factor = available / geometry.total;
                  return Stack(
                    children: [
                      PositionedDirectional(
                        start: gutter + x * factor,
                        top: 1,
                        width: available * factor,
                        height: 3,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: muted(context).withValues(alpha: .58),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          if (addHeight >= 48)
            SizedBox(height: addHeight, child: widget.add)
          else if (addHeight > 0)
            SizedBox(
              height: addHeight,
              child: SingleChildScrollView(primary: false, child: widget.add),
            ),
        ],
      );
    },
  );
}
