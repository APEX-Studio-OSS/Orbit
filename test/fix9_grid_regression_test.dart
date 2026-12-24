import 'support/settle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/designer/sheet_viewport.dart';
import 'package:orbit/ui/grid_geometry.dart';

const _fields = <OrbitGridColumn>[
  OrbitGridColumn('ID', ['1'], type: 'INTEGER', keyField: true, marks: 2),
  OrbitGridColumn('Name', ['Ash'], type: 'TEXT', marks: 2),
  OrbitGridColumn('Roll', ['NULL'], type: 'INTEGER', marks: 1),
  OrbitGridColumn('Grade', ['A'], type: 'TEXT'),
];

Finder _by(String id) => find.byKey(ValueKey<String>(id));

Widget _part(String id) => ColoredBox(
  key: ValueKey<String>(id),
  color: const Color(0xffebf5fd),
  child: Center(child: Text(id, maxLines: 1)),
);

Widget _frame({
  required double width,
  required double restoredX,
  required TextDirection direction,
  required List<String> taps,
}) => MaterialApp(
  home: Scaffold(
    body: Directionality(
      textDirection: direction,
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          key: const ValueKey<String>('viewport'),
          width: width,
          height: 320,
          child: SheetViewport(
            key: const ValueKey<String>('school'),
            rows: 2,
            rowId: (i) => 'row-$i',
            draftRow: (_) => false,
            deleted: (_) => false,
            columns: _fields,
            signature: 'school-v1',
            initial: [restoredX, 0.0],
            onScroll: (_) {},
            header: (col) => _part('h$col'),
            gutter: (row) => _part('g$row'),
            cell: (row, col) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps.add('$row/$col'),
              child: _part('v$row-$col'),
            ),
            add: _part('add'),
            active: null,
          ),
        ),
      ),
    ),
  ),
);

void _pinned(WidgetTester tester, TextDirection direction) {
  final view = tester.getRect(_by('viewport'));
  double leading(Rect r) => direction == TextDirection.ltr ? r.left : r.right;
  for (final id in ['g-1', 'g0', 'g1']) {
    expect(_by(id), findsOneWidget);
    final rect = tester.getRect(_by(id));
    expect(leading(rect), closeTo(leading(view), 0.75), reason: id);
    expect(view.contains(rect.center), isTrue, reason: id);
  }
  expect(tester.takeException(), isNull);
}

void _fits(WidgetTester tester, TextDirection direction) {
  _pinned(tester, direction);
  final view = tester.getRect(_by('viewport'));
  final gutter = tester.getRect(_by('g-1'));
  final rtl = direction == TextDirection.rtl;
  debugPrint('R5 fits $direction view=$view gutter=$gutter');
  var previous = rtl ? gutter.left : gutter.right;
  for (var i = 0; i < _fields.length; i++) {
    expect(_by('h$i'), findsOneWidget);
    final h = tester.getRect(_by('h$i'));
    expect(rtl ? h.right : h.left, closeTo(previous, 0.75));
    expect(h.width, greaterThan(0));
    previous = rtl ? h.left : h.right;
    for (final row in [0, 1]) {
      final cell = tester.getRect(_by('v$row-$i'));
      final number = tester.getRect(_by('g$row'));
      expect(cell.left, closeTo(h.left, 0.75));
      expect(cell.right, closeTo(h.right, 0.75));
      expect(cell.center.dy, closeTo(number.center.dy, 0.75));
      expect(view.contains(cell.center), isTrue);
    }
  }
}

void main() {
  void schoolTest(String name, WidgetTesterCallback body) {
    testWidgets(name, (tester) async {
      // Use the same logical window for the supplied 664 dp fit case on a
      // phone-sized Android target. The live app route uses native sizing.
      await tester.binding.setSurfaceSize(const Size(800, 600));
      try {
        await body(tester);
      } finally {
        await tester.binding.setSurfaceSize(null);
      }
    });
  }

  for (final direction in TextDirection.values) {
    schoolTest('R5 system insets cannot move cells into Add row $direction', (
      tester,
    ) async {
      tester.view.padding = FakeViewPadding(
        top: 49 * tester.view.devicePixelRatio,
        bottom: 24 * tester.view.devicePixelRatio,
      );
      addTearDown(tester.view.resetPadding);
      final taps = <String>[];
      await tester.pumpWidget(
        _frame(width: 664, restoredX: 178, direction: direction, taps: taps),
      );
      _fits(tester, direction);
      final header = tester.getRect(_by('h0'));
      final first = tester.getRect(_by('v0-0'));
      expect(first.top, closeTo(header.bottom, 0.75));
      final add = tester.getRect(_by('add'));
      expect(
        tester.getRect(_by('v1-0')).bottom,
        lessThanOrEqualTo(add.top + 0.75),
      );
      await tester.tap(_by('v1-0'));
      expect(taps, ['1/0']);
    });
    schoolTest('R5 restores a fitting School grid without a gap $direction', (
      tester,
    ) async {
      final taps = <String>[];
      await tester.pumpWidget(
        _frame(width: 664, restoredX: 178, direction: direction, taps: taps),
      );
      _fits(tester, direction);
      await tester.settleOrbit();
      _fits(tester, direction);
      await tester.tap(_by('v0-1'));
      await tester.tap(_by('v1-3'));
      expect(taps, ['0/1', '1/3']);
    });

    schoolTest(
      'R5 preserves the leading edge as an overflow grid fits $direction',
      (tester) async {
        final taps = <String>[];
        Widget atWidth(double width) => _frame(
          width: width,
          restoredX: 0,
          direction: direction,
          taps: taps,
        );
        await tester.pumpWidget(atWidth(212));
        await tester.settleOrbit();
        _pinned(tester, direction);
        final start =
            tester.getRect(_by('viewport')).topCenter + const Offset(0, 70);
        final gesture = await tester.startGesture(start);
        final delta = direction == TextDirection.ltr ? -34.0 : 34.0;
        for (var n = 0; n < 6; n++) {
          await gesture.moveBy(Offset(delta, 0));
          await tester.pump(const Duration(milliseconds: 16));
          _pinned(tester, direction);
        }
        await gesture.up();
        await tester.settleOrbit();
        _pinned(tester, direction);
        debugPrint(
          'R5 overflow $direction ${tester.getRect(_by("viewport"))} last ${_by("v0-3").evaluate().isEmpty ? "offscreen" : tester.getRect(_by("v0-3"))}',
        );
        expect(_by('v0-3').hitTestable(), findsOneWidget);
        await tester.tap(_by('v0-3'));
        expect(taps, ['0/3']);

        await tester.pumpWidget(atWidth(664));
        _fits(tester, direction);
        await tester.pump(const Duration(milliseconds: 16));
        _fits(tester, direction);
        await tester.settleOrbit();
        _fits(tester, direction);
        await tester.tap(_by('v1-0'));
        expect(taps, ['0/3', '1/0']);
      },
    );
  }
}
