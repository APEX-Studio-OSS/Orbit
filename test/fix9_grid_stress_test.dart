import 'support/settle.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/designer/sheet_viewport.dart';
import 'package:orbit/ui/grid_geometry.dart';

void main() {
  for (final direction in TextDirection.values) {
    testWidgets(
      'R5 interrupted snaps, sparse pages, wheel and column limits $direction',
      (t) async {
        final grid = GlobalKey<SheetViewportState>();
        final hits = <(int, int)>[];
        final view = find.byKey(grid);
        Finder part(String id) => find.byKey(ValueKey(id));
        Widget piece(String id) => ColoredBox(
          key: ValueKey(id),
          color: Colors.white,
          child: Center(
            child: Text(
              id,
              style: const TextStyle(fontSize: 9),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
        Future<void> show(
          double width,
          int count,
          int page, {
          double scale = 1,
          int rows = 3,
        }) async {
          await t.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: Directionality(
                    textDirection: direction,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: width,
                        height: 400,
                        child: SheetViewport(
                          key: grid,
                          signature: 'School-$count',
                          sampleKey: ('database-${page % 2}', page, rows),
                          initial: const [178, 0],
                          columns: [
                            for (var i = 0; i < count; i++)
                              OrbitGridColumn(
                                i == 2
                                    ? 'Long column name with multiple words'
                                    : 'c$i',
                                page.isEven ? ['001'] : ['a longer sample $i'],
                                type: 'TEXT',
                              ),
                          ],
                          rows: rows,
                          rowId: (r) => '$page-$r',
                          draftRow: (_) => false,
                          deleted: (_) => false,
                          onScroll: (_) {},
                          header: (i) => piece('h$i'),
                          gutter: (j) => piece('n${j < 0 ? 0 : 99997 + j}'),
                          cell: (j, i) => GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => hits.add((j, i)),
                            child: piece('c$j-$i'),
                          ),
                          add: piece('add'),
                          active: null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(t.takeException(), isNull);
        }

        void check(int count, {int rows = 3}) {
          final outer = t.getRect(view);
          final band = t.getRect(part('n0'));
          double leading(Rect r) =>
              direction == TextDirection.ltr ? r.left : r.right;
          expect(leading(band), closeTo(leading(outer), .75));
          var visible = 0;
          for (var i = 0; i < count; i++) {
            if (part('h$i').evaluate().isEmpty) continue;
            final head = t.getRect(part('h$i'));
            visible++;
            for (var j = 0; j < rows; j++) {
              final cell = t.getRect(part('c$j-$i'));
              final fixed = t.getRect(part('n${99997 + j}'));
              expect(leading(fixed), closeTo(leading(outer), .75));
              expect(head.left, closeTo(cell.left, .75));
              expect(head.right, closeTo(cell.right, .75));
              expect(fixed.center.dy, closeTo(cell.center.dy, .75));
            }
          }
          expect(visible, greaterThan(0));
        }

        await show(290, 32, 1);
        check(32);
        final delta = direction == TextDirection.ltr ? -270.0 : 270.0;
        await t.fling(view, Offset(delta, 0), 1750);
        await t.pump(const Duration(milliseconds: 16));
        check(32);
        await show(715, 1, 2);
        check(1);
        await t.pump(const Duration(milliseconds: 16));
        check(1);
        await t.settleOrbit();
        check(1);
        await t.tap(part('c1-0'));
        expect(hits, [(1, 0)]);
        await show(450, 4, 3, rows: 0);
        check(4, rows: 0);
        await show(400, 32, 4, scale: 1.5);
        check(32);
        await t.settleOrbit();
        final start = t.getRect(view).topCenter + const Offset(0, 95);
        final pointer = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
        await pointer.addPointer(location: start);
        await pointer.moveTo(start);
        await t.sendEventToBinding(
          PointerScrollEvent(
            position: start,
            kind: ui.PointerDeviceKind.mouse,
            scrollDelta: Offset(-delta, 0),
          ),
        );
        await t.pump();
        check(32);
        expect(grid.currentState!.horizontal.offset, greaterThan(0));
        await t.settleOrbit();
        for (final n in [2, 4, 32, 1, 4]) {
          await show(710, n, n);
          check(n);
          await t.pump(const Duration(milliseconds: 16));
          check(n);
        }
        await pointer.removePointer();
        await t.settleOrbit();
        await t.pumpWidget(const SizedBox());
        expect(t.takeException(), isNull);
      },
    );
  }
}
