import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/keyboard_rotation.dart';
import 'package:orbit/app/workspace.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/features/designer/design.dart';
import 'package:orbit/features/designer/table_controls.dart';
import 'package:orbit/ui/controls.dart';

import 'checkpoint/limits_test.dart' show capture;
import 'fix9_windows_test.dart' show fonts;
import 'support/interface.dart';
import 'support/settle.dart';
import 'workspace_test.dart' show Local;

Future<GlobalKey> _mount(
  WidgetTester t,
  Size window,
  double dpr,
  double scale,
  bool dark, {
  String owner = 'Arrow',
}) async {
  final dir = Directory.systemTemp.createTempSync('orbit-adaptive-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final db = Store(dir.path);
  final pid = db.create(owner);
  for (final sql in [
    'CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT,Roll INTEGER,Grade TEXT)',
    "INSERT INTO School VALUES(1,'Ash',17,'A')",
    "INSERT INTO School VALUES(2,'Jo',6,'B')",
    'CREATE TABLE Teachers(ID INTEGER PRIMARY KEY,SchoolID INTEGER REFERENCES School(ID))',
  ]) {
    db.apply(db.submit(pid, Statement(sql)) as Review);
  }
  db.close();
  final key = GlobalKey();
  t.view.devicePixelRatio = dpr;
  t.view.physicalSize = window * dpr;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: theme(dark ? Brightness.dark : Brightness.light),
      home: Workspace(Local(dir.path)),
      builder: (c, child) => RepaintBoundary(
        key: key,
        child: Directionality(
          textDirection: dark ? TextDirection.rtl : TextDirection.ltr,
          child: MediaQuery(
            data: MediaQuery.of(c).copyWith(
              padding: EdgeInsets.only(
                top: 16,
                bottom: MediaQuery.viewInsetsOf(c).bottom > 0 ? 0 : 12,
              ),
              textScaler: TextScaler.linear(scale),
              highContrast: dark,
            ),
            child: KeyboardRotation(child: child!),
          ),
        ),
      ),
    ),
  );
  await t.settleOrbit();
  await expectDatabase(t, owner);
  return key;
}

Future<void> _close(WidgetTester t) async {
  expect(t.takeException(), isNull);
  await t.pumpWidget(const SizedBox());
  await t.settleOrbit();
}

Future<void> _edit(WidgetTester t) async {
  await revealControl(t, find.text('Design'));
  await revealControl(t, find.text('School'));
  await revealControl(t, find.text('Jo'));
  await revealControl(t, find.text('Jo').last);
  await t.enterText(valueInput, '001');
  await t.settleOrbit();
}

void main() {
  setUpAll(fonts);
  for (final dark in [false, true]) {
    for (final (width, height, scale, dpr, ime) in const [
      (320, 568, 1.0, 3.0, 252.0),
      (320, 568, 2.0, 3.0, 252.0),
      (700, 620, 1.3, 2.625, 339.0),
      (700, 620, 2.0, 2.625, 339.0),
    ]) {
      testWidgets(
        'C09 Delete Row scrolls above Save $width x $height scale $scale dark $dark',
        (t) async {
          final key = await _mount(
            t,
            Size(width.toDouble(), height.toDouble()),
            dpr,
            scale,
            dark,
          );
          await _edit(t);
          final node = t.widget<TextField>(valueInput).focusNode!;
          expect(node.hasFocus, isTrue);
          for (final keyboard in [ime, 0.0]) {
            t.view.viewInsets = FakeViewPadding(bottom: keyboard * dpr);
            await t.settleOrbit();
            final pill = find
                .ancestor(
                  of: find.text('Delete Row'),
                  matching: find.bySubtype<TextButton>(),
                )
                .last;
            final position = Scrollable.of(t.element(pill)).position;
            expect(position.maxScrollExtent, greaterThan(0));
            position.jumpTo(position.maxScrollExtent);
            await t.settleOrbit();
            final target = t.getRect(pill);
            final dock = t.getRect(find.byType(TableDock));
            final name = 'delete-$width-$scale-$dark-$keyboard';
            debugPrint(
              'EDITOR $name target=$target dock=$dock scroll=${position.pixels} focus=${node.hasFocus}',
            );
            await capture(t, key, name);
            expect(pill.hitTestable(), findsOneWidget);
            expect(find.text('Save').hitTestable(), findsOneWidget);
            expect(target.bottom, lessThanOrEqualTo(dock.top + .01));
            expect(target.top, greaterThanOrEqualTo(16));
            expect(dock.bottom, lessThanOrEqualTo(height - keyboard + .1));
            expect(t.widget<TextField>(valueInput).controller!.text, '001');
          }
          await _close(t);
        },
      );
    }
    testWidgets(
      'C09 320 x 662 2x DPR3 real header, readable search and Back $dark',
      (t) async {
        final key = await _mount(
          t,
          const Size(320, 662),
          3,
          2,
          dark,
          owner: 'Arrow Long Study Database 2026',
        );
        await openDatabases(t);
        final field = find.byType(TextField).hitTestable().first;
        final hintText = t.widget<TextField>(field).decoration!.hint! as Text;
        final label = hintText.data!;
        expect(hintText.semanticsLabel, 'Search Databases');
        final text = find.text(label);
        final hint = t.renderObject<RenderBox>(text);
        final context = t.element(text);
        final style = DefaultTextStyle.of(
          context,
        ).style.merge(t.widget<Text>(text).style);
        final p = TextPainter(
          text: TextSpan(style: style, text: label),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout(maxWidth: hint.size.width);
        debugPrint(
          'DIRECTORY scale=2 dpr=3 dark=$dark width=${hint.size.width} hint=$label overflow=${p.didExceedMaxLines}',
        );
        await capture(t, key, 'directory-$dark');
        expect(p.didExceedMaxLines, isFalse);
        p.dispose();
        expect(find.text('Recent'), findsOneWidget);
        expect(find.text('Storage'), findsOneWidget);
        expect(
          t
              .getRect(find.text('Recent'))
              .overlaps(t.getRect(find.text('Storage'))),
          isFalse,
        );
        expect(
          t.getRect(find.text('Databases').hitTestable().last).top,
          greaterThanOrEqualTo(16),
        );
        await t.enterText(field, 'Study');
        await t.settleOrbit();
        expect(find.text('Arrow Long Study Database 2026'), findsOneWidget);
        await revealControl(t, find.byTooltip('Clear Search'));
        await revealControl(t, find.byTooltip('Back'));
        await expectDatabase(t, 'Arrow Long Study Database 2026');
        await _close(t);
      },
    );
    testWidgets(
      'C09 400 x 880 1.3x keyboard, picker, rename and activity calendar $dark',
      (t) async {
        final key = await _mount(t, const Size(400, 880), 2.625, 1.3, dark);
        await openDatabases(t);
        await revealControl(t, find.byTooltip('Manage Arrow'));
        await revealControl(t, find.text('Rename'));
        final field = find.byType(EditableText).hitTestable().last;
        await t.showKeyboard(field);
        final input = t.widget<EditableText>(field);
        expect(input.controller.selection.isCollapsed, isTrue);
        await t.enterText(field, 'Arrow draft');
        t.view.viewInsets = const FakeViewPadding(bottom: 840);
        await t.settleOrbit();
        expect(input.focusNode.hasFocus, isTrue);
        await capture(t, key, 'rename-$dark');
        t.view.viewInsets = const FakeViewPadding();
        await t.settleOrbit();
        await revealControl(t, find.text('Cancel'));
        await revealControl(t, find.byTooltip('Back'));
        await expectDatabase(t, 'Arrow');
        await revealControl(t, find.byTooltip('Menu'));
        await revealControl(t, find.text('Settings'));
        await revealControl(t, find.byTooltip('Choose Activity Date'));
        expect(find.byType(DatePickerDialog), findsOneWidget);
        await capture(t, key, 'calendar-$dark');
        await t.binding.handlePopRoute();
        await t.settleOrbit();
        expect(find.byType(DatePickerDialog), findsNothing);
        await _close(t);
      },
    );
    for (final (width, height, dpr, scale) in const [
      (600, 960, 1.5, 1.5),
      (1280, 800, 1.0, 1.3),
      (1600, 900, 1.5, 2.0),
    ]) {
      testWidgets(
        'C09 $width x $height scale $scale dpr $dpr links, pointer, keyboard, long names $dark',
        (t) async {
          const owner = 'Arrow • Classroom Financial Statements Worksheet 2026';
          final key = await _mount(
            t,
            Size(width.toDouble(), height.toDouble()),
            dpr,
            scale,
            dark,
            owner: owner,
          );
          Future<void> mouse(Finder f) async {
            await t.tap(
              f.hitTestable().first,
              kind: ui.PointerDeviceKind.mouse,
            );
            await t.settleOrbit();
          }

          await mouse(find.text('Design'));
          await mouse(find.byTooltip('Teachers.SchoolID references School.ID'));
          await capture(t, key, 'sheet-$width-$dark');
          expect(find.text('Edit Link').hitTestable(), findsOneWidget);
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.settleOrbit();
          expect(find.text('Edit Link'), findsNothing);
          await mouse(find.text('New Table'));
          final field = find.byType(TextField).hitTestable().first;
          const draft =
              'Student progress and detailed attendance for the entire semester';
          await t.enterText(field, draft);
          await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await t.settleOrbit();
          final entry = t.widget<TextField>(field).controller!;
          expect(entry.text, draft);
          expect(entry.selection.extentOffset, draft.length - 1);
          expect(
            find
                .descendant(
                  of: find.byType(TableDock),
                  matching: find.text('Create Table'),
                )
                .hitTestable(),
            findsOneWidget,
          );
          await capture(t, key, 'form-$width-$dark');
          await _close(t);
        },
      );
    }
    testWidgets(
      'C09 bidirectional breakpoints retain focus, draft, scroll and camera with sheet dark=$dark',
      (t) async {
        final dpr = dark ? 1.5 : 2.0;
        await _mount(t, const Size(599, 880), dpr, dark ? 1.5 : 1.3, dark);
        final sizes = [599, 600, 599, 839, 840, 839, 1199, 1200, 1199, 599];
        Future<void> resize(int w) async {
          t.view.physicalSize = Size(w.toDouble(), 880) * dpr;
          await t.settleOrbit();
          expect(t.takeException(), isNull);
        }

        await _edit(t);
        final field = t.widget<TextField>(valueInput);
        const draft = TextEditingValue(
          text: 'Student',
          selection: TextSelection(baseOffset: 1, extentOffset: 4),
          composing: TextRange(start: 0, end: 5),
        );
        t.testTextInput.updateEditingValue(draft);
        t.view.viewInsets = FakeViewPadding(bottom: 290 * dpr);
        await t.settleOrbit();
        final scroll = Scrollable.of(
          t.element(find.text('Delete Row')),
        ).position;
        expect(scroll.pixels, greaterThan(0));
        for (final w in sizes) {
          await resize(w);
          expect(
            t.widget<TextField>(valueInput).controller,
            same(field.controller),
          );
          expect(field.controller!.value, draft);
          expect(field.focusNode!.hasFocus, isTrue);
          expect(valueInput.hitTestable(), findsOneWidget);
          expect(
            Scrollable.of(t.element(find.text('Delete Row'))).position,
            same(scroll),
          );
          expect(scroll.pixels, greaterThan(0));
          expect(find.text('Save').hitTestable(), findsOneWidget);
          debugPrint(
            'EDITOR-RESIZE $w dpr=$dpr scroll=${scroll.pixels} range=${field.controller!.selection} ime=${field.controller!.value.composing}',
          );
        }
        t.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'SZent',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );
        await t.pump();
        expect(field.controller!.text, 'SZent');
        t.view.viewInsets = const FakeViewPadding();
        await t.settleOrbit();
        await keyboardStep(t);
        await revealControl(t, find.byTooltip('Back'));
        await revealControl(t, find.byTooltip('Zoom In'));
        final scene = t.state<DesignerState>(find.byType(Designer));
        final camera = scene.camera.value.clone();
        await openDatabases(t);
        await revealControl(t, find.byTooltip('Manage Arrow'));
        await revealControl(t, find.text('Rename'));
        final focus = find.byType(EditableText).hitTestable().last;
        await t.showKeyboard(focus);
        final input = t.widget<EditableText>(focus);
        t.testTextInput.updateEditingValue(draft);
        t.view.viewInsets = FakeViewPadding(bottom: 250 * dpr);
        await t.settleOrbit();
        final sheet = t.element(find.byType(BottomSheet));
        for (final w in sizes) {
          await resize(w);
          expect(t.element(find.byType(BottomSheet)), same(sheet));
          expect(input.controller.value, draft);
          expect(input.focusNode.hasFocus, isTrue);
          expect(find.text('Rename Database'), findsOneWidget);
          expect(find.text('Cancel').hitTestable(), findsOneWidget);
          expect(scene.camera.value, camera);
          debugPrint(
            'SHEET-RESIZE $w dpr=$dpr camera=${scene.zoom} focus=${input.focusNode.hasFocus}',
          );
        }
        t.view.viewInsets = const FakeViewPadding();
        await t.settleOrbit();
        await revealControl(t, find.text('Cancel'));
        await revealControl(t, find.byTooltip('Back'));
        expect(scene.camera.value, camera);
        expect(find.byTooltip('Fit All Tables').hitTestable(), findsOneWidget);
        await _close(t);
      },
    );
  }
}
