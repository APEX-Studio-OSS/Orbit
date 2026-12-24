import 'support/settle.dart';
import 'support/interface.dart';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/main.dart';
import 'recovery_widgets_test.dart' show ControlledRepository;

void main() => registerDesigner();
void registerDesigner() {
  late Directory dir;
  late Store db;
  late String pid;
  late ControlledRepository repo;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('orbit-designer-');
    repo = ControlledRepository(dir.path);
    db = Store(dir.path);
    pid = db.create('Arrow');
  });
  tearDown(() {
    db.close();
    dir.deleteSync(recursive: true);
  });
  void write(String sql) => db.apply(db.submit(pid, Statement(sql)) as Review);
  Future<void> mount(WidgetTester t) async {
    await t.pumpWidget(Orbit(repo));
    await t.settleOrbit();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    expect(f, findsWidgets);
    await t.ensureVisible(f.first);
    await t.settleOrbit();
    await t.tap(f.hitTestable().first);
    await t.settleOrbit();
  }

  Future<void> press(WidgetTester t, String s) => tap(t, find.text(s));
  Future<void> grid(WidgetTester t) async {
    await mount(t);
    await press(t, 'Design');
    await press(t, 'School');
  }

  testWidgets(
    'R3 locked keyless row cannot finish active insert, next skips unsupported columns',
    (t) async {
      write('CREATE TABLE School(Name TEXT, binary BLOB, Grade TEXT)');
      write("INSERT INTO School VALUES('saved',42,'A')");
      await grid(t);
      await press(t, 'Add Row');
      await t.enterText(valueInput, '001');
      await t.settleOrbit();
      await press(t, 'saved');
      expect(find.textContaining('Read only'), findsWidgets);
      expect(t.widget<TextField>(valueInput).controller!.text, '001');
      await t.pump(const Duration(seconds: 6));
      await t.settleOrbit();
      await t.testTextInput.receiveAction(TextInputAction.next);
      await t.settleOrbit();
      expect(find.byType(ChoiceChip), findsAtLeastNWidgets(3));
      await keyboardStep(t);
      await t.enterText(valueInput, 'B');
      await keyboardStep(t);
      await press(t, 'Save');
      expect(
        db.withDb(
          pid,
          (d) => d
              .select('SELECT * FROM School')
              .map((r) => r.values.toList())
              .toList(),
        ),
        [
          ['saved', 42, 'A'],
          ['001', null, 'B'],
        ],
      );
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'R4 Values deliberate omission persists through Done, next, explicit empty and cancel',
    (t) async {
      db.withDb(
        pid,
        (d) => d.execute(
          "CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT DEFAULT 'real',Grade TEXT)",
        ),
      );
      await grid(t);
      await press(t, 'Add Row');
      expect(find.text('Values'), findsNothing);
      await press(t, 'Use Default');
      await keyboardStep(t);
      await keyboardStep(t);
      expect(find.textContaining('Enter at least one value'), findsOneWidget);
      expect(find.text('Values'), findsNothing);
      await press(t, 'Empty Text');
      await keyboardStep(t);
      expect(db.withDb(pid, (d) => d.select('SELECT * FROM School')), isEmpty);
      await press(t, 'Save');
      await press(t, 'School');
      await press(t, 'Add Row');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.settleOrbit();
      expect(
        db.withDb(
          pid,
          (d) => d.select('SELECT * FROM School').single.values.toList(),
        ),
        [1, 'real', ''],
      );
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final recreate in [true, false]) {
    testWidgets(
      'R1a R1b R2a R2b restored drafts survive conflicting chat, scoped discard and two restarts recreate=$recreate',
      (t) async {
        final owner = uid();
        db.chatId = owner;
        const ddl = 'CREATE TABLE School(Name TEXT)';
        write(ddl);
        write('CREATE TABLE Other(Name TEXT)');
        final h = db.home(reopen: true);
        final draft = <String, dynamic>{
          'pid': pid,
          'chat': owner,
          'revision': h['revision'],
          'schema': h['schema'],
          'token': uid(),
          'done': 0,
          'ops': [
            for (final table in ['School', 'Other'])
              {
                'id': uid(),
                'kind': 'insert',
                'table': table,
                'patch': {'Name': 'old $table'},
              },
          ],
        };
        db.state(pid, {
          'design': true,
          'draft': 'SELECT 987',
          'draftTarget': pid,
          'canvases': {pid: draft},
          'sessions': {
            pid: {
              'table': 'School',
              'undo': {
                for (final table in ['School', 'Other'])
                  table: {
                    'past': ['old $table'],
                  },
              },
              'detached': [
                for (final table in ['School', 'Other'])
                  {
                    'table': table,
                    'editing': {'text': 'value $table'},
                  },
              ],
            },
          },
        });
        db.chatId = uid();
        write('DROP TABLE School');
        if (recreate) write(ddl);
        db.chatId = owner;
        await mount(t);
        await tap(t, find.byTooltip('Menu'));
        await press(
          t,
          db.recent().firstWhere((c) => c['id'] == owner)['title'],
        );
        await press(t, 'Design · Arrow');
        if (find.text('Design').hitTestable().evaluate().isNotEmpty) {
          await press(t, 'Design');
        }
        expect(find.textContaining('The database changed'), findsOneWidget);
        expect(find.text('Open in SQL'), findsNothing);
        expect(find.text('Save'), findsNothing);
        expect(db.chatState(owner)['canvases'][pid], draft);
        await press(t, 'Discard Value');
        await press(t, 'Cancel');
        expect(db.chatState(owner)['sessions'][pid]['detached'], hasLength(2));
        await press(t, 'Discard Value');
        await press(t, 'Discard');
        await press(t, 'Discard These Edits');
        await press(t, 'Discard');
        await t.pumpWidget(const SizedBox());
        for (var i = 0; i < 2; i++) {
          db.close();
          db = Store(dir.path)..chatId = owner;
          final state = db.home(reopen: true)['state'];
          expect(state['draft'], 'SELECT 987');
          expect(state['canvases'][pid]['ops'], [draft['ops'][1]]);
          expect(state['sessions'][pid]['undo'].keys, ['Other']);
          expect(state['sessions'][pid]['detached'].single['table'], 'Other');
          expect(
            db.withDb(pid, (d) => d.select('SELECT * FROM Other')),
            isEmpty,
          );
          if (recreate) {
            expect(
              db.withDb(pid, (d) => d.select('SELECT * FROM School')),
              isEmpty,
            );
          }
        }
      },
    );
  }
}
