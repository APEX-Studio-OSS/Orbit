import 'support/settle.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/workspace.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/ui/controls.dart';
import 'package:orbit/features/designer/design.dart';
import 'recovery_widgets_test.dart' show ControlledRepository;
import 'support/interface.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'R13 R14 Column size, insertion, inline expansion and restore disabled=$reduced',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 844);
        addTearDown(t.view.reset);
        final dir = Directory.systemTemp.createTempSync('orbit-create-');
        final db = Store(dir.path);
        addTearDown(() {
          db.close();
          dir.deleteSync(recursive: true);
        });
        final pid = db.create('Ground');
        final repo = ControlledRepository(dir.path);
        await t.pumpWidget(
          MaterialApp(
            theme: theme(reduced ? Brightness.dark : Brightness.light),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(390, 844),
                disableAnimations: reduced,
              ),
              child: Workspace(repo),
            ),
          ),
        );
        await t.settleOrbit();
        await createFromActions(t);
        await t.enterText(find.byType(TextField).first, 'School');
        await t.settleOrbit();
        await defineId(t);
        final state = t.state<DesignerState>(find.byType(Designer));
        final col = find.byKey(const ValueKey('add-column-card'));
        double y() =>
            t.getRect(col).top + Scrollable.of(t.element(col)).position.pixels;
        final row = find.byKey(const ValueKey('add-row-card'));
        expect(col, findsOneWidget);
        expect(row, findsNothing);
        expect(find.text('SQL'), findsNothing);
        expect(find.bySemanticsLabel('Add Column'), findsOneWidget);
        final r = t.getRect(col);
        expect(r.height, greaterThanOrEqualTo(76));
        expect(r.width, greaterThanOrEqualTo(345));
        final qty = state.fields(state.selected!).length;
        final start = y();
        final pt = Offset(reduced ? r.left + 20 : r.right - 20, r.center.dy);
        await t.tapAt(pt);
        await t.tapAt(pt);
        await t.pump();
        for (int frame = 0; frame < 4; frame++) {
          await t.pump(const Duration(milliseconds: 15));
        }
        final mid = y();
        await t.settleOrbit();
        final end = y();
        debugPrint('Add Column disabled=$reduced y=$start mid=$mid end=$end');
        expect(state.fields(state.selected!), hasLength(qty + 1));
        expect(mid, greaterThan(start));
        if (reduced) {
          expect(mid, end);
        } else {
          expect(mid, lessThan(end));
        }
        expect(find.text('Add Column'), findsOneWidget);
        expect(
          t.widget<TextField>(find.byType(TextField).last).focusNode!.hasFocus,
          isTrue,
        );
        await t.enterText(find.byType(TextField).last, 'Name');
        await t.settleOrbit();
        final options = find.byTooltip('Options For Name');
        final before = y(), anchor = t.getCenter(options);
        await t.tap(options);
        await t.pump();
        for (int frame = 0; frame < 4; frame++) {
          await t.pump(const Duration(milliseconds: 15));
        }
        final half = y();
        await t.settleOrbit();
        final after = y();
        debugPrint(
          'Options disabled=$reduced y=$before mid=$half end=$after anchor=$anchor',
        );
        expect(half, greaterThan(before));
        if (reduced) {
          expect(half, after);
        } else {
          expect(half, lessThan(after));
        }
        await revealControl(t, find.text('Primary Key'));
        expect(
          find.textContaining('ID is already the primary key'),
          findsOneWidget,
        );
        await revealControl(t, find.byTooltip('Collapse Name'));
        expect(find.text('Add Column'), findsOneWidget);
        expect(
          db.withDb(
            pid,
            (d) =>
                d.select("SELECT name FROM sqlite_master WHERE name='School'"),
          ),
          isEmpty,
        );
        await revealControl(t, find.byTooltip('Undo'));
        expect(find.text('Name'), findsNothing);
        await revealControl(t, find.byTooltip('Redo'));
        expect(find.text('Name'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
