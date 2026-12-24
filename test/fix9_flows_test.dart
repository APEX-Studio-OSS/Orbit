import 'support/settle.dart';
import 'support/interface.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/main.dart';
import 'recovery_widgets_test.dart' show ControlledRepository;

void main() {
  late Directory dir;
  late ControlledRepository repo;
  late Store db;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('orbit-flow-');
    db = Store(dir.path);
    repo = ControlledRepository(dir.path);
  });
  tearDown(() {
    db.close();
    dir.deleteSync(recursive: true);
  });
  Future<void> start(WidgetTester t) async {
    await t.pumpWidget(Orbit(repo));
    await t.settleOrbit();
  }

  Future<void> click(WidgetTester t, Finder f) async {
    expect(f, findsWidgets);
    await t.ensureVisible(f.last);
    await t.settleOrbit();
    expect(
      f.hitTestable(),
      findsWidgets,
      reason: 'The revealed control must accept a pointer event',
    );
    await t.tap(f.hitTestable().last);
    await t.settleOrbit();
  }

  Future<void> press(WidgetTester t, String name) => click(t, find.text(name));
  Future<void> tap(WidgetTester t, String name) =>
      click(t, find.byTooltip(name));
  Future<void> type(WidgetTester t, String text) async {
    final input = find.byType(TextField).last;
    await t.ensureVisible(input);
    await t.settleOrbit();
    await t.enterText(input, text);
    await t.settleOrbit();
  }

  Future<void> sql(WidgetTester t, String query) async {
    await type(t, query);
    await tap(t, 'Run');
  }

  testWidgets(
    'START first SELECT, blank chats and lazy publication of exactly one Workspace',
    (t) async {
      await start(t);
      expect(db.projects(), isEmpty);
      await tap(t, 'New Chat');
      expect(db.recent(), isEmpty);
      await sql(t, 'SELECT 745 AS score');
      expect(find.text('745'), findsOneWidget);
      await sql(t, 'CREATE TABLE Books(title TEXT)');
      expect(db.projects().single['name'], 'Workspace');
      expect(
        db.withDb(
          db.projects().single['id'],
          (d) => d.select('SELECT count(*) FROM Books').single.values.single,
        ),
        0,
      );
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'DB1 FORM Arrow and Ground direct creation, fixed column order, rows, Done and scoped Save',
    (t) async {
      final a = db.create('Arrow'), b = db.create('Ground', select: false);
      await start(t);
      for (final id in [a, b]) {
        final name = id == a ? 'Arrow' : 'Ground';
        if (id == b) {
          await openDatabases(t);
          await press(t, 'Ground');
        }
        await expectDatabase(t, name);
        await createFromActions(t);
        await t.enterText(find.byType(TextField).first, 'School');
        await defineId(t);
        await press(t, 'Add Column');
        await type(t, 'Name');
        await press(t, 'Add Column');
        await type(t, 'name');
        expect(find.text('Choose a different name'), findsWidgets);
        await type(t, 'Roll');
        await press(t, 'Add Column');
        await type(t, 'Grade');
        expect(find.byTooltip('Move column 3'), findsNothing);
        expect(find.text('Move up'), findsNothing);
        await tap(t, 'Undo');
        expect(find.text('Grade'), findsNothing);
        await tap(t, 'Redo');
        expect(find.text('Grade'), findsOneWidget);
        await press(t, 'Create Table');
        expect(
          db.withDb(
            id,
            (d) => d
                .select('pragma table_info(School)')
                .map((r) => r['name'].toString().toLowerCase())
                .toList(),
          ),
          ['id', 'name', 'roll', 'grade'],
        );
        await press(t, 'Design');
        await press(t, 'School');
        await press(t, 'Add Row');
        await type(t, id == a ? '001' : '002');
        await keyboardStep(t);
        expect(db.withDb(id, (d) => d.select('SELECT * FROM School')), isEmpty);
        await tap(t, 'Undo');
        await tap(t, 'Redo');
        await press(t, 'Save');
        expect(find.byTooltip('Fit All Tables'), findsOneWidget);
        await press(t, 'SQL');
        db.close();
        db = Store(dir.path);
        for (final prior in [a, if (id == b) b]) {
          expect(
            db.withDb(
              prior,
              (d) => d.select('SELECT Name FROM School').single['Name'],
            ),
            prior == a ? '001' : '002',
          );
        }
      }
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'R2a R2b interrupted discard retains exact operation and undo until durable removal',
    (t) async {
      final pid = db.create('Arrow');
      final owner = uid();
      db.chatId = owner;
      db.apply(
        db.submit(pid, Statement('CREATE TABLE School(Name TEXT)')) as Review,
      );
      final h = db.home(reopen: true);
      final draft = <String, dynamic>{
        'pid': pid,
        'chat': owner,
        'revision': h['revision'],
        'schema': h['schema'],
        'token': uid(),
        'done': 0,
        'ops': [
          {
            'kind': 'insert',
            'table': 'School',
            'id': uid(),
            'patch': {'Name': '001'},
          },
        ],
      };
      db.state(pid, {
        'design': true,
        'canvases': {pid: draft},
        'sessions': {
          pid: {
            'undo': {
              'School': {
                'past': ['snapshot'],
              },
            },
          },
        },
      });
      db.chatId = uid();
      db.apply(db.submit(pid, Statement('DROP TABLE School')) as Review);
      db.chatId = owner;
      await start(t);
      await tap(t, 'Menu');
      await press(t, db.recent().firstWhere((c) => c['id'] == owner)['title']);
      await press(t, 'Discard These Edits');
      repo.failSaves = true;
      await press(t, 'Discard');
      expect(db.chatState(owner)['canvases'][pid], draft);
      expect(db.chatState(owner)['sessions'][pid]['undo'], contains('School'));
      expect(find.text('Discard These Edits'), findsOneWidget);
      repo.failSaves = false;
      if (find.text('Retry').hitTestable().evaluate().isNotEmpty) {
        await press(t, 'Retry');
      }
      await t.pump(const Duration(seconds: 5));
      await t.settleOrbit();
      await press(t, 'Discard These Edits');
      await press(t, 'Discard');
      await t.pumpWidget(const SizedBox());
      for (var n = 0; n < 2; n++) {
        db.close();
        db = Store(dir.path)..chatId = owner;
        expect(db.chatState(owner)['canvases']?[pid], isNull);
        expect(db.chatState(owner)['sessions']?[pid]?['undo'], isNull);
        expect(
          db.cat
              .select('SELECT has_draft FROM chat WHERE id=?', [owner])
              .single
              .values
              .single,
          0,
        );
      }
    },
  );
}
