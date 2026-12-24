import 'support/settle.dart';
import 'support/interface.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/features/designer/design.dart';
import 'package:orbit/main.dart';
import 'recovery_widgets_test.dart' show ControlledRepository;

void main() {
  late Directory root;
  late ControlledRepository repo;
  late Store db;
  late String pid;
  void write(String sql) => db.apply(db.submit(pid, Statement(sql)) as Review);
  setUp(() {
    root = Directory.systemTemp.createTempSync('orbit-ui-');
    db = Store(root.path);
    pid = db.create('Arrow');
    repo = ControlledRepository(root.path);
  });
  tearDown(() {
    db.close();
    root.deleteSync(recursive: true);
  });
  Future<void> press(WidgetTester t, Finder f) async {
    expect(f, findsWidgets);
    await t.ensureVisible(f.first);
    await t.settleOrbit();
    await t.tap(f.hitTestable().first);
    await t.settleOrbit();
  }

  Future<void> tap(WidgetTester t, String text) => press(t, find.text(text));
  Future<void> mount(WidgetTester t) async {
    if (!t.testTextInput.isRegistered) {
      t.testTextInput.register();
      addTearDown(t.testTextInput.unregister);
    }
    await t.pumpWidget(Orbit(repo));
    await t.settleOrbit();
  }

  DesignerState screen(WidgetTester t) =>
      t.state<DesignerState>(find.byType(Designer));
  Future<void> restart(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    db.close();
    db = Store(root.path);
    repo = ControlledRepository(root.path);
    await mount(t);
  }

  testWidgets(
    'A05 real edit Done Undo, retain across chat deletion, Redo and save once',
    (t) async {
      write('CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT)');
      write("INSERT INTO School VALUES(1,'Initial')");
      await mount(t);
      await tap(t, 'Design');
      await tap(t, 'School');
      await tap(t, 'Initial');
      await press(t, find.text('Initial').last);
      await t.enterText(valueInput, 'Retained');
      await keyboardStep(t);
      await press(t, find.byTooltip('Undo'));
      final owner = screen(t).widget.chat;
      expect(await screen(t).widget.flush(), isTrue);
      expect(db.chatState(owner)['canvases'][pid], isNull);
      await t.pumpWidget(const SizedBox());
      final next = db.deleteChat(
        owner,
        db.chatScope(owner)['stamp'],
      )[pid]['id'];
      await restart(t);
      await press(t, find.byTooltip('Menu'));
      await tap(t, 'School');
      expect(screen(t).widget.chat, next);
      await press(t, find.byTooltip('Redo'));
      expect(find.text('Retained'), findsOneWidget);
      await tap(t, 'Save');
      for (var i = 0; i < 2; i++) {
        await restart(t);
        db.withDb(pid, (d) {
          expect(
            d.select('SELECT Name FROM School').single['Name'],
            'Retained',
          );
          expect(
            d
                .select('SELECT count(*) FROM _orbit_receipts')
                .single
                .values
                .first,
            3,
          );
        });
      }
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final plus in [true, false]) {
    testWidgets(
      'A07 named definition cancellation and rejected discard then durable discard plus=$plus',
      (t) async {
        await mount(t);
        if (plus) {
          await createFromActions(t);
        } else {
          await tap(t, 'Design');
          await tap(t, 'New Table');
        }
        await t.enterText(find.byType(TextField).first, 'DraftTable');
        await t.enterText(find.byType(TextField).last, 'Code');
        await t.settleOrbit();
        final owner = screen(t).widget.chat;
        expect(await screen(t).widget.flush(), isTrue);
        expect(jsonEncode(db.chatState(owner)), contains('DraftTable'));
        // A regular editor has no discard. Only obsolete work can be
        // explicitly removed from the scoped recovery surface.
        expect(find.text('Discard edits'), findsNothing);
        await t.pumpWidget(const SizedBox());
        db.chatId = uid();
        write('CREATE TABLE RevisionChange(ID INTEGER)');
        await restart(t);
        await press(t, find.byTooltip('Menu'));
        await tap(t, db.recent().firstWhere((r) => r['id'] == owner)['title']);
        expect(find.text('Recover Values'), findsOneWidget);
        expect(find.textContaining('DraftTable'), findsWidgets);
        Future<void> begin() async {
          await tap(t, 'Discard These Edits');
        }

        await begin();
        await tap(t, 'Cancel');
        expect(jsonEncode(db.chatState(owner)), contains('DraftTable'));
        await begin();
        repo.failSaves = true;
        await tap(t, 'Discard');
        expect(jsonEncode(db.chatState(owner)), contains('DraftTable'));
        expect(find.textContaining('DraftTable'), findsWidgets);
        repo.failSaves = false;
        expect(await screen(t).widget.flush(), isTrue);
        await t.pump(const Duration(seconds: 6));
        await t.settleOrbit();
        await begin();
        await tap(t, 'Discard');
        for (var i = 0; i < 2; i++) {
          await restart(t);
          expect(
            jsonEncode(db.chatState(owner)),
            isNot(contains('DraftTable')),
          );
          expect(db.recent().where((r) => r['id'] == owner), isEmpty);
          expect(
            db.withDb(
              pid,
              (d) => d.select(
                "SELECT 1 FROM sqlite_schema WHERE name='DraftTable'",
              ),
            ),
            isEmpty,
          );
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'A06 real Books link history survives Classes rename, cold Undo Redo and atomic Save',
    (t) async {
      write('CREATE TABLE School(ID INTEGER PRIMARY KEY)');
      write('INSERT INTO School VALUES(1)');
      write(
        'CREATE TABLE Books(ID INTEGER PRIMARY KEY,school INTEGER,Title TEXT)',
      );
      write("INSERT INTO Books VALUES(1,1,'Before')");
      await mount(t);
      await tap(t, 'Design');
      await tap(t, 'Books');
      await tap(t, 'Columns · 3');
      await press(t, find.byTooltip('Options For school'));
      await tap(t, 'Link To Another Table');
      await chooseLink(t, 'School', 'ID');
      await tap(t, 'Rows · 1');
      await tap(t, 'Before');
      await press(t, find.text('Before').last);
      await t.enterText(valueInput, 'School');
      await keyboardStep(t);
      final owner = screen(t).widget.chat;
      expect(screen(t).track.past.length, 2);
      screen(t).back();
      await t.settleOrbit();
      await tap(t, 'School');
      await t.enterText(find.byType(TextField).first, 'Classes');
      await t.settleOrbit();
      await tap(t, 'Save');
      expect(
        db.withDb(
          pid,
          (d) =>
              d.select("SELECT name FROM sqlite_schema WHERE name='Classes'"),
        ),
        hasLength(1),
      );
      await restart(t);
      await press(t, find.byTooltip('Menu'));
      await tap(t, db.recent().firstWhere((c) => c['id'] == owner)['title']);
      screen(t).open('Books');
      await t.settleOrbit();
      await press(t, find.byTooltip('Undo'));
      expect(find.text('Before'), findsOneWidget);
      expect(screen(t).fields('Books')[1]['ref']['table'], 'Classes');
      await press(t, find.byTooltip('Redo'));
      expect(find.text('School'), findsOneWidget);
      await tap(t, 'Save');
      for (var i = 0; i < 2; i++) {
        await restart(t);
        db.withDb(pid, (d) {
          expect(
            d.select('PRAGMA foreign_key_list(Books)').single['table'],
            'Classes',
          );
          expect(d.select('SELECT * FROM Books').single.values.toList(), [
            1,
            1,
            'School',
          ]);
          expect(d.select('PRAGMA foreign_key_check'), isEmpty);
        });
      }
      await t.pumpWidget(const SizedBox());
    },
  );
}
