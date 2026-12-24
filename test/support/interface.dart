import 'settle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/designer/inline_cell.dart';

Finder get valueInput => find.descendant(
  of: find.byType(InlineCell),
  matching: find.byType(TextField),
);
Finder databaseLabel(String name) => find.descendant(
  of: find.byKey(const ValueKey('current-database')),
  matching: find.text(name),
);
// A real Android route can have no scheduled frames while the database
// directory or the destination is still being fetched. Never tap a second time.
Future<void> expectDatabase(WidgetTester t, String name) async {
  final current = databaseLabel(name);
  for (var wait = 0; wait < 60 && current.evaluate().isEmpty; wait++) {
    await t.pump(const Duration(milliseconds: 50));
  }
  await t.settleOrbit();
  expect(
    current,
    findsOneWidget,
    reason: 'Expected workspace to finish opening $name',
  );
}

Future<void> revealControl(WidgetTester t, Finder f) async {
  expect(f, findsWidgets);
  await t.ensureVisible(f.first);
  await t.settleOrbit();
  await t.tap(f.hitTestable().first);
  await t.settleOrbit();
}

Future<void> openDatabases(WidgetTester t) async {
  await revealControl(t, find.byKey(const ValueKey('current-database')));
}

/// The builder opens with one blank field, without an implicit primary key.
Future<void> defineId(WidgetTester t) async {
  final fields = find.byType(TextField);
  expect(fields, findsNWidgets(2));
  expect(t.widget<TextField>(fields.last).controller!.text, isEmpty);
  await t.enterText(fields.last, 'ID');
  await t.settleOrbit();
  await revealControl(t, find.byTooltip('Options For ID'));
  await revealControl(t, find.text('Text').last);
  await revealControl(t, find.text('Whole Number'));
  await revealControl(t, find.text('Primary Key'));
  expect(find.textContaining('Primary Key'), findsWidgets);
  await revealControl(t, find.byTooltip('Collapse ID'));
}

Future<void> chooseLink(WidgetTester t, String table, String key) async {
  await revealControl(t, find.text('Choose Table'));
  await revealControl(t, find.text(table));
  await revealControl(t, find.text('Choose Column'));
  await revealControl(t, find.text(key).last);
  expect(find.text(table), findsWidgets);
  expect(find.text(key), findsWidgets);
}

Future<void> createFromActions(WidgetTester t) async {
  expect(find.byTooltip('SQL actions'), findsNothing);
  await revealControl(t, find.text('Design'));
  await revealControl(t, find.text('New Table'));
}

Future<void> keyboardStep(WidgetTester t) async {
  final input = t.widget<TextField>(valueInput);
  expect(find.text('Next'), findsNothing);
  expect(find.text('Done'), findsNothing);
  expect(input.focusNode!.hasFocus, isTrue);
  await t.testTextInput.receiveAction(input.textInputAction!);
  await t.settleOrbit();
}
