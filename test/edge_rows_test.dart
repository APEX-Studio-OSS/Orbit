import 'support/settle.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/workspace.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/ui/controls.dart';
import 'recovery_widgets_test.dart' show ControlledRepository;
import 'support/interface.dart';

void main() {
  for (final count in [0, 1, 4, 10, 320]) {
    for (final reduced in [true, false]) {
      testWidgets(
        'R13 R14 real cardinality $count accessible full width Add with motion disabled=$reduced',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = const Size(390, 844);
          addTearDown(t.view.reset);
          final dir = Directory.systemTemp.createTempSync('orbit-row-count-');
          final db = Store(dir.path);
          addTearDown(() {
            db.close();
            dir.deleteSync(recursive: true);
          });
          final pid = db.create('Arrow');
          db.withDb(pid, (d) {
            d.execute(
              'CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT,Roll INTEGER,Grade TEXT)',
            );
            for (var i = 1; i <= count; i++) {
              d.execute("INSERT INTO School VALUES (?, ?, ?, 'A')", [
                i,
                'মীরা $i',
                i + 20,
              ]);
            }
          });
          final repo = ControlledRepository(dir.path);
          await t.pumpWidget(
            MaterialApp(
              theme: theme(reduced ? Brightness.dark : Brightness.light),
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(390, 844),
                  disableAnimations: reduced,
                  textScaler: TextScaler.linear(count == 4 ? 1.6 : 1),
                ),
                child: Directionality(
                  textDirection: count == 4
                      ? TextDirection.rtl
                      : TextDirection.ltr,
                  child: Workspace(repo),
                ),
              ),
            ),
          );
          await t.settleOrbit();
          await revealControl(t, find.text('Design'));
          await revealControl(t, find.text('School'));
          final row = find.byKey(const ValueKey('add-row-card'));
          final col = find.byKey(const ValueKey('add-column-card'));
          expect(row, findsOneWidget);
          expect(col, findsNothing);
          expect(find.text('SQL'), findsNothing);
          expect(find.byTooltip('Next'), findsNothing);
          await t.ensureVisible(row);
          await t.settleOrbit();
          expect(find.bySemanticsLabel('Add Row'), findsOneWidget);
          Rect content() => t
              .getRect(row)
              .translate(0, Scrollable.of(t.element(row)).position.pixels);
          final start = content();
          final rect = t.getRect(row);
          expect(rect.height, greaterThanOrEqualTo(76));
          expect(rect.width, greaterThanOrEqualTo(345));
          expect(
            rect.bottom,
            lessThanOrEqualTo(t.getRect(find.text('Save')).top),
          );
          if (count == 1) {
            final tile = find
                .ancestor(
                  of: find.text('মীরা 1'),
                  matching: find.byType(ListTile),
                )
                .first;
            final card = t.getRect(tile);
            expect((card.left - rect.left).abs(), lessThanOrEqualTo(2));
            expect((card.right - rect.right).abs(), lessThanOrEqualTo(2));
            expect(card.bottom, lessThan(rect.top));
          }
          final pt = Offset(
            reduced ? rect.right - 20 : rect.left + 20,
            rect.center.dy,
          );
          await t.tapAt(pt);
          await t.tapAt(pt);
          await t.pump();
          for (int frame = 0; frame < 4; frame++) {
            await t.pump(const Duration(milliseconds: 15));
          }
          if (count <= 1) {
            final middle = content();
            await t.settleOrbit();
            final end = content();
            debugPrint(
              'Insert y count=$count disabled=$reduced ${start.top} ${middle.top} ${end.top}',
            );
            expect(middle.top, greaterThan(start.top));
            if (!reduced) expect(middle.top, lessThan(end.top));
            if (reduced) expect(middle.top, end.top);
          }
          await t.settleOrbit();
          expect(valueInput, findsOneWidget);
          expect(t.widget<TextField>(valueInput).focusNode!.hasFocus, isTrue);
          expect(find.textContaining('1 new'), findsOneWidget);
          expect(row, findsOneWidget);
          expect(
            db.withDb(
              pid,
              (d) =>
                  d.select("SELECT count(*) FROM School").single.values.single,
            ),
            count,
          );
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
        },
      );
    }
  }
}
