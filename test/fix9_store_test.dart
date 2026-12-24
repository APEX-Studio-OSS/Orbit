import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/table_blueprint.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/engine/execution.dart';

void main() => registerSafety();
void registerSafety() {
  group('Fix9 storage', () {
    late Directory dir;
    late Store db;
    late String owner, a;
    const ddl =
        "CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT,Roll INTEGER,Grade TEXT)";
    void write(String sql) => db.apply(db.submit(a, Statement(sql)) as Review);
    List<List<Object?>> rows(String table) =>
        db.withDb(a, (d) => read(d, Statement('SELECT * FROM $table'))).rows;
    Json insert(String table, Json patch) => {
      'kind': 'insert',
      'table': table,
      'id': uid(),
      'patch': patch,
      if (patch.isEmpty) 'intent': true,
    };
    Json stage(List<Json> ops) {
      final h = db.home(reopen: true);
      final draft = <String, dynamic>{
        'chat': owner,
        'pid': a,
        'token': uid(),
        'schema': h['schema'],
        'revision': h['revision'],
        'ops': ops,
        'done': 0,
      };
      db.state(a, {
        'draftTarget': a,
        'draft': 'SELECT 87',
        'canvases': {a: draft},
        'sessions': {
          a: {
            'undo': {
              for (final op in ops) op['table']: ['pending'],
            },
          },
        },
      });
      return draft;
    }

    Json canvas() => db.chatState(owner)['canvases'][a];
    void reopen() {
      db.close();
      db = Store(dir.path)..chatId = owner;
      expect(db.home(reopen: true)['diagnostic'], isNull);
      expect(
        db.withDb(
          a,
          (d) => d.select('PRAGMA integrity_check').single.values.single,
        ),
        'ok',
      );
    }

    setUp(() {
      dir = Directory.systemTemp.createTempSync('orbit9-');
      db = Store(dir.path)..chatId = owner = uid();
      a = db.create('Arrow');
      write(ddl);
      write('CREATE TABLE Other(Name TEXT)');
    });
    tearDown(() {
      db.close();
      dir.deleteSync(recursive: true);
    });
    test(
      'R1a R1b R2a obsolete same DDL refuses Save, Copy, transfer and prior review across two reopens',
      () {
        final draft = stage([
          insert('School', {'Name': '001'}),
          insert('Other', {'Name': 'safe'}),
        ]);
        final old = db.reviewDesign(a, draft, 'School', 0);
        final state = db.chatState(owner);
        db.chatId = uid();
        write('DROP TABLE School');
        write(ddl);
        for (var i = 0; i < 2; i++) {
          reopen();
          expect(() => db.apply(old, direct: true), throwsA(isA<Problem>()));
          expect(() => db.previewDesign(a, draft, 0), throwsA(isA<Problem>()));
          expect(
            () => db.reviewDesign(a, draft, 'School', 0),
            throwsA(isA<Problem>()),
          );
          expect(canvas(), draft);
          expect(db.chatState(owner), state);
          expect(rows('School'), isEmpty);
          expect(rows('Other'), isEmpty);
        }
      },
    );
    test(
      'R1c EDIT a matched receipt advances compatible B once, mismatched chat cannot apply',
      () {
        final draft = stage([
          insert('School', {'Name': '001'}),
          insert('Other', {'Name': 'safe'}),
        ]);
        final one = db.reviewDesign(a, draft, 'School', 0);
        db.chatId = uid();
        expect(() => db.apply(one, direct: true), throwsA(isA<Problem>()));
        db.chatId = owner;
        final acknowledged = db.apply(one, direct: true);
        db.settleDesign(acknowledged.id, a, true);
        reopen();
        expect(rows('School'), [
          [1, '001', null, null],
        ]);
        expect(rows('Other'), isEmpty);
        expect(canvas()['revision'], greaterThan(draft['revision']));
        expect(canvas()['ops'], [draft['ops'][1]]);
        db.apply(db.reviewDesign(a, canvas(), 'Other', 0), direct: true);
        reopen();
        expect(rows('Other'), [
          ['safe'],
        ]);
        expect(db.chatState(owner)['draft'], 'SELECT 87');
        expect(db.chatState(owner)['canvases'][a], isNull);
      },
    );
    test(
      'R1c R2b delayed approval cannot remove newer draft or unrelated SQL',
      () {
        final old = db.reviewDesign(
          a,
          stage([
            insert('School', {'Name': 'first'}),
          ]),
          'School',
          0,
        );
        final fresh = stage([
          insert('School', {'Name': 'second'}),
        ]);
        expect(() => db.apply(old, direct: true), throwsA(isA<Problem>()));
        reopen();
        expect(canvas(), fresh);
        expect(db.chatState(owner)['draft'], 'SELECT 87');
        expect(rows('School'), isEmpty);
      },
    );
    test(
      'R4 intentional omission versus empty text and NULL stored with auto ID',
      () {
        db.withDb(a, (d) {
          d.execute('DROP TABLE School');
          d.execute(
            "CREATE TABLE School(ID INTEGER PRIMARY KEY, Name TEXT DEFAULT 'new', Roll INTEGER, Grade TEXT)",
          );
        });
        final empty = stage([insert('School', {})]);
        expect(
          () => db.reviewDesign(a, empty, 'School', 0),
          throwsA(anyOf(isA<Problem>(), isA<DesignIssue>())),
        );
        expect(canvas(), empty);
        final draft = stage([
          insert('School', {'Grade': 'A'}),
          insert('School', {'Name': ''}),
          insert('School', {'Name': null}),
        ]);
        final review = db.reviewDesign(a, draft, 'School', 0);
        expect(rows('School'), isEmpty);
        db.apply(review, direct: true);
        reopen();
        expect(rows('School'), [
          [1, 'new', null, 'A'],
          [2, '', null, null],
          [3, null, null, null],
        ]);
      },
    );
    test(
      'DB1 DB2 Arrow Ground same table with different IDs and markers after repeated switch',
      () {
        write("INSERT INTO School(Name) VALUES('Arrow001')");
        final arrow = a;
        db.chatId = uid();
        final ground = db.create('Ground');
        expect(ground, isNot(arrow));
        a = ground;
        write(ddl);
        write("INSERT INTO School(Name) VALUES('Ground002')");
        db.chatId = owner;
        a = arrow;
        for (final next in [ground, arrow, ground, arrow]) {
          db.switchTo(a, next);
          a = next;
          reopen();
          expect(db.home(reopen: true)['project']['id'], a);
          expect(
            rows('School').single[1],
            a == arrow ? 'Arrow001' : 'Ground002',
          );
        }
      },
    );
  });
}
