import 'support/settle.dart';
import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/main.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/domain/models.dart';
import 'support/interface.dart';
import 'recovery_widgets_test.dart' show ControlledRepository;

void main() {
  late Directory dir;
  late ControlledRepository repo;
  late Store db;
  late String arrow, ground;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('orbit-manual-review');
    db = Store(dir.path);
    arrow = db.create('Arrow');
    ground = db.create('Ground', select: false);
    repo = ControlledRepository(dir.path);
    for (final pid in [ground, arrow]) {
      db.home(select: pid);
      for (final sql in [
        'CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT UNIQUE,Roll INTEGER,Grade TEXT)',
        "INSERT INTO School VALUES(1,'${pid == arrow ? 'Mira Sen' : 'Ava Kim'}',22,'A')",
      ]) {
        db.apply(db.submit(pid, Statement(sql)) as Review);
      }
    }
  });
  tearDown(() {
    db.close();
    dir.deleteSync(recursive: true);
  });
  Future<void> mount(WidgetTester t) async {
    if (!t.testTextInput.isRegistered) {
      t.testTextInput.register();
      addTearDown(t.testTextInput.unregister);
    }
    await t.pumpWidget(Orbit(repo));
    await t.settleOrbit();
  }

  Future<void> press(WidgetTester t, String label) =>
      revealControl(t, find.text(label));
  Future<void> tip(WidgetTester t, String label) =>
      revealControl(t, find.byTooltip(label));
  final label = find.byKey(const ValueKey('current-database'));
  Future<void> run(WidgetTester t, String sql) async {
    await t.enterText(find.byType(TextField), sql);
    await t.settleOrbit();
    await tip(t, 'Run');
  }

  testWidgets(
    'R04 R05 R06 Ground and Arrow share a chronological chat but no draft or receipt target',
    (t) async {
      await mount(t);
      expect(databaseLabel('Arrow'), findsOneWidget);
      expect(t.widget<Semantics>(label).properties.button, isTrue);
      await run(t, 'USE Ground;');
      expect(databaseLabel('Ground'), findsOneWidget);
      expect(find.text('Switched to Ground'), findsOneWidget);
      final command = t
          .widgetList<SelectableText>(find.byType(SelectableText))
          .singleWhere((w) => w.textSpan?.toPlainText() == 'USE Ground;');
      expect(
        command.textSpan!.children!
            .whereType<TextSpan>()
            .singleWhere((s) => s.text == 'USE')
            .style
            ?.color,
        isNotNull,
      );
      expect(find.bySemanticsLabel('Switched to Ground'), findsOneWidget);
      expect(find.byTooltip('Copy SQL'), findsOneWidget);
      await run(t, 'USE Arrow;');
      expect(databaseLabel('Arrow'), findsOneWidget);
      expect(find.byTooltip('Copy SQL'), findsNWidgets(2));
      final owner = db.recent().first['id'];
      db.chatId = owner;
      final pair = db.history(arrow);
      expect(pair.map((a) => a.sql), ['USE Arrow;', 'USE Ground;']);
      expect(pair.map((a) => a.originId), [ground, arrow]);
      expect(pair.map((a) => a.databaseId), [arrow, ground]);
      await run(t, 'us ground;');
      expect(find.textContaining('Unsupported command. Check'), findsOneWidget);
      expect(find.textContaining('resource limits'), findsNothing);
      expect(find.byTooltip('Explain error'), findsNothing);
      await run(t, 'USE Missing;');
      expect(databaseLabel('Arrow'), findsOneWidget);
      expect(find.textContaining('Database unavailable.'), findsOneWidget);
      expect(db.history(arrow).length, 4);
      expect(db.history(arrow).take(2).every((a) => a.error != null), isTrue);
      await t.enterText(find.byType(TextField), 'SELECT 601;');
      await t.settleOrbit();
      await press(t, 'Design');
      expect(t.widget<Semantics>(label).properties.button, isTrue);
      await revealControl(t, label);
      for (final obsolete in ['Tables & links', 'Review unfinished work']) {
        expect(find.text(obsolete), findsNothing);
      }
      await tip(t, 'Back');
      expect(db.history(arrow).length, 4);
      await revealControl(t, label);
      await press(t, 'Ground');
      await expectDatabase(t, 'Ground');
      expect(find.byTooltip('Fit All Tables'), findsOneWidget);
      expect(db.history(ground).first.sql, isEmpty);
      expect(db.history(ground).first.kind, 'switch');
      expect(db.history(ground).length, 5);
      await press(t, 'School');
      expect(find.text('Ava Kim'), findsOneWidget);
      expect(find.text('Mira Sen'), findsNothing);
      expect(label, findsNothing);
      await tip(t, 'Back');
      await press(t, 'SQL');
      await t.enterText(find.byType(TextField), 'SELECT 702;');
      await t.settleOrbit();
      for (final target in ['Arrow', 'Ground']) {
        await press(t, 'Design');
        await revealControl(t, label);
        await press(t, target);
        await expectDatabase(t, target);
        await press(t, 'SQL');
        expect(
          t.widget<TextField>(find.byType(TextField)).controller!.text,
          target == 'Arrow' ? 'SELECT 601;' : 'SELECT 702;',
        );
      }
      expect(db.history(ground).length, 7);
      expect(db.preference('active'), ground);
      expect(db.history(ground).last.originName, 'Arrow');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'R03 R06 a delayed write blocks routing and repeated submission',
    (t) async {
      await mount(t);
      repo.delayedSubmit = Completer<void>();
      await t.enterText(
        find.byType(TextField),
        "INSERT INTO School(Name) VALUES('Private');",
      );
      await t.settleOrbit();
      await t.tap(find.byTooltip('Run'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 180));
      expect(find.byTooltip('Stop'), findsOneWidget);
      await t.tap(find.text('Design'));
      await t.pump();
      expect(find.byTooltip('New Table'), findsNothing);
      expect(t.widget<Semantics>(label).properties.button, isTrue);
      expect(t.widget<Semantics>(label).properties.onTap, isNull);
      expect(repo.submits, 1);
      repo.delayedSubmit!.complete();
      await t.settleOrbit();
      expect(db.preference('active'), arrow);
      expect(
        db.withDb(arrow, (d) => d.select('SELECT * FROM School')),
        hasLength(1),
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'R13 R14 Add with incomplete number preserves exact draft, Unicode IME and row counts',
    (t) async {
      await mount(t);
      await press(t, 'Design');
      await press(t, 'School');
      await press(t, 'Add Row');
      const sample = TextEditingValue(
        text: 'বাংলা\nMira',
        selection: TextSelection(baseOffset: 1, extentOffset: 4),
        composing: TextRange(start: 0, end: 5),
      );
      final controller = t.widget<TextField>(valueInput).controller!;
      t.testTextInput.updateEditingValue(sample);
      await t.settleOrbit();
      await press(t, 'Add Row');
      expect(controller.value, sample);
      expect(find.textContaining('Finish composing'), findsOneWidget);
      controller.clearComposing();
      await keyboardStep(t);
      await t.enterText(valueInput, '-');
      await t.settleOrbit();
      await press(t, 'Add Row');
      expect(controller.text, '-');
      expect(find.text('1 saved · 1 new'), findsOneWidget);
      expect(t.widget<TextField>(valueInput).textAlign, TextAlign.end);
      await t.enterText(valueInput, '0');
      await keyboardStep(t);
      await t.enterText(valueInput, '001');
      await keyboardStep(t);
      expect(
        db.withDb(arrow, (d) => d.select('SELECT * FROM School')),
        hasLength(1),
      );
      await press(t, 'Save');
      expect(
        db.withDb(
          arrow,
          (d) => d
              .select(
                'SELECT ID,Name,Roll,Grade,typeof(Roll),typeof(Grade) FROM School WHERE ID=2',
              )
              .single
              .values
              .toList(),
        ),
        [2, sample.text, 0, '001', 'integer', 'text'],
      );
      expect(
        db.withDb(ground, (d) => d.select('SELECT * FROM School')),
        hasLength(1),
      );
      await t.pumpWidget(const SizedBox());
    },
  );
}
