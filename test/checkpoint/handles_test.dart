import 'package:orbit/app/workspace.dart';
import '../support/settle.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/ui/controls.dart';
import 'package:orbit/data/store.dart';
import '../support/interface.dart';
import '../recovery_widgets_test.dart' show ControlledRepository;

void main() {
  for (final direction in [-1, 1]) {
    for (final tone in Brightness.values) {
      testWidgets('R38 inline handles retire at edge $direction under $tone', (
        t,
      ) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 844);
        addTearDown(t.view.reset);
        final dir = Directory.systemTemp.createTempSync('orbit-overlay-');
        final db = Store(dir.path);
        addTearDown(() {
          db.close();
          dir.deleteSync(recursive: true);
        });
        final id = db.create('Arrow');
        db.withDb(id, (d) {
          d.execute(
            'CREATE TABLE School(ID INTEGER PRIMARY KEY, Name TEXT, Roll INTEGER, Grade TEXT)',
          );
          for (var i = 1; i <= 16; i++) {
            d.execute("INSERT INTO School VALUES(?,?,?,'A')", [
              i,
              'Student$i',
              i + 20,
            ]);
          }
        });
        await t.pumpWidget(
          MaterialApp(
            theme: theme(tone),
            home: Workspace(ControlledRepository(dir.path)),
          ),
        );
        await t.settleOrbit();
        await revealControl(t, find.text('Design'));
        await revealControl(t, find.text('School'));
        await revealControl(t, find.text('Student6'));
        await revealControl(t, find.text('Student6').last);
        await t.settleOrbit();
        expect(valueInput, findsOneWidget);
        final control = t.widget<TextField>(valueInput).controller!;
        expect(control.text, 'Student6');
        final edit = find.descendant(
          of: valueInput,
          matching: find.byType(EditableText),
        );
        final state = t.state<EditableTextState>(edit);
        final rp = state.renderEditable;
        final loc = rp.localToGlobal(
          rp.getLocalRectForCaret(const TextPosition(offset: 3)).center,
        );
        await t.longPressAt(loc);
        await t.settleOrbit();
        expect(control.selection.textInside(control.text), 'Student6');
        final handles = find.byWidgetPredicate(
          (w) =>
              w is CustomPaint &&
              w.painter.runtimeType.toString().contains(
                'TextSelectionHandlePainter',
              ),
        );
        expect(handles, findsNWidgets(2));
        final header = t.getRect(find.byTooltip('Back').first);
        final dock = t.getRect(find.text('Save').last);
        final field = t.getRect(edit);
        final h0 = t.getRect(handles.at(0));
        final h1 = t.getRect(handles.at(1));
        debugPrint('PICK $direction $tone $header $dock $field $h0 $h1');
        for (final h in [h0, h1]) {
          expect(h.top, greaterThan(header.bottom));
          expect(h.bottom, lessThan(dock.top));
          expect(h.left, greaterThanOrEqualTo(0));
          expect(h.right, lessThanOrEqualTo(390));
        }
        final drag = await t.startGesture(
          Offset(284, direction < 0 ? dock.top - 80 : header.bottom + 290),
        );
        for (int n = 0; n < 24; n++) {
          await drag.moveBy(Offset(0, direction * 37.0));
          await t.pump(const Duration(milliseconds: 24));
          await t.pump();
          if (handles.evaluate().isEmpty) break;
        }
        await drag.up();
        await t.settleOrbit();
        debugPrint(
          'EDGE $direction $tone handles=${handles.evaluate().length} field=${t.getRect(edit)}',
        );
        if (direction < 0) {
          expect(t.getRect(edit).top, lessThan(header.bottom));
        } else {
          expect(t.getRect(edit).top, greaterThan(dock.top - 52));
        }
        expect(handles, findsNothing);
        expect(t.widget<TextField>(valueInput).focusNode!.hasFocus, isFalse);
        expect(control.text, 'Student6');
        expect(t.takeException(), isNull);
        db.withDb(id, (d) {
          expect(
            d.select('SELECT Name FROM School WHERE ID=6').single['Name'],
            'Student6',
          );
        });
        await t.pumpWidget(const SizedBox());
        await t.settleOrbit();
      });
    }
  }
}
