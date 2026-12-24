import 'package:orbit/app/keyboard_rotation.dart';
import 'package:orbit/ui/orbit_controls.dart';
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
  for (final page in ['sql', 'rename', 'table']) {
    for (final tone in Brightness.values) {
      testWidgets(
        'Rotation preserves the live $page editor, range and composition in $tone',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = const Size(412, 892);
          addTearDown(t.view.reset);
          final dir = Directory.systemTemp.createTempSync('orbit-editing-');
          final db = Store(dir.path);
          addTearDown(() {
            db.close();
            dir.deleteSync(recursive: true);
          });
          db.create('Arrow');
          await t.pumpWidget(
            MaterialApp(
              theme: theme(tone),
              builder: (c, child) => KeyboardRotation(child: child!),
              home: Workspace(ControlledRepository(dir.path)),
            ),
          );
          await t.settleOrbit();
          await expectDatabase(t, 'Arrow');
          if (page == 'rename') {
            await openDatabases(t);
            await revealControl(
              t,
              find.byWidgetPredicate(
                (w) => w is OrbitAction && w.label == 'Manage Arrow',
              ),
            );
            await revealControl(t, find.text('Rename'));
            expect(find.text('Rename Database'), findsOneWidget);
          }
          if (page == 'table') {
            await revealControl(t, find.text('Design'));
            await revealControl(t, find.text('New Table'));
          }
          final field = find.byType(EditableText).hitTestable().first;
          await t.showKeyboard(field);
          await t.pump();
          final before = t.widget<EditableText>(field);
          final focused = before.focusNode;
          final editor = before.controller;
          expect(focused.hasFocus, isTrue);
          expect(Theme.of(t.element(field)).brightness, tone);
          const sample = TextEditingValue(
            text: 'ABবাংলাXY',
            selection: TextSelection(baseOffset: 2, extentOffset: 5),
            composing: TextRange(start: 2, end: 7),
          );
          t.testTextInput.updateEditingValue(sample);
          await t.settleOrbit();
          expect(editor.value, sample);
          for (final size in [
            const Size(818, 410),
            const Size(892, 412),
            const Size(1024, 740),
            const Size(412, 892),
          ]) {
            t.view.physicalSize = size;
            t.view.viewInsets = FakeViewPadding(
              bottom: size.width == 818
                  ? 284
                  : size.height < 500
                  ? 135
                  : 260,
            );
            await t.settleOrbit();
            final live = find.byWidgetPredicate(
              (w) => w is EditableText && w.focusNode.hasFocus,
            );
            expect(live, findsOneWidget);
            final active = t.widget<EditableText>(live);
            expect(active.controller, same(editor));
            expect(active.focusNode, same(focused));
            expect(t.testTextInput.hasAnyClients, isTrue);
            expect(editor.value, sample);
            final bounds = t.getRect(live);
            expect(
              bounds.bottom,
              lessThanOrEqualTo(size.height - t.view.viewInsets.bottom + 1),
            );
            if (size.width == 818 && page != 'rename') {
              final back = find
                  .byTooltip(page == 'sql' ? 'Menu' : 'Back')
                  .hitTestable()
                  .first;
              final header = t.getRect(back);
              final action = t.getRect(
                page == 'sql'
                    ? find.byKey(const ValueKey('current-database'))
                    : find.text('Create Table').last,
              );
              debugPrint('LAND $page $header $action $bounds');
              expect(header.top, greaterThanOrEqualTo(0));
              expect(header.bottom, lessThanOrEqualTo(126));
              expect(action.bottom, lessThanOrEqualTo(126));
              expect(action.overlaps(bounds), isFalse);
              expect(header.overlaps(bounds), isFalse);
              if (page == 'table') {
                expect(find.byType(TextField), findsNWidgets(2));
                expect(
                  t
                      .widget<TextField>(find.byType(TextField).last)
                      .controller!
                      .text,
                  isEmpty,
                );
              }
            }
            expect(bounds.top, greaterThanOrEqualTo(0));
            expect(t.takeException(), isNull);
            debugPrint(
              '$page $size $tone $bounds ${editor.selection} ${editor.value.composing}',
            );
          }
          const next = TextEditingValue(
            text: 'ABzলাXY',
            selection: TextSelection.collapsed(offset: 3),
          );
          t.testTextInput.updateEditingValue(next);
          await t.pump();
          expect(editor.value, next);
          await t.pumpWidget(const SizedBox());
          await t.settleOrbit();
        },
      );
    }
  }
}
