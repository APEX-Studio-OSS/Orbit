import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/data/store.dart';
import 'support/fix1/transfer.dart';
import 'package:orbit/domain/models.dart';
import 'support/fix1/query.dart';
import 'support/fix1/row_edit.dart';
import 'package:orbit/engine/execution.dart';
import 'package:orbit/engine/schema.dart';
import 'package:orbit/engine/worker.dart';

void main() => registerReliability();

void registerReliability() {
  group('Orbit reliability', () {
    late Directory root;
    late Store store;
    late String pid;
    setUp(() {
      root = Directory.systemTemp.createTempSync('orbit-review-');
      store = Store(root.path);
      pid = store.create('Classroom');
    });
    tearDown(() {
      store.close();
      root.deleteSync(recursive: true);
    });
    Review review(String sql) => store.submit(pid, Statement(sql)) as Review;
    void apply(String sql) => store.apply(review(sql));
    List<Relation> tables() => store.withDb(pid, schema);
    List<Cells> rows(String sql) =>
        store.withDb(pid, (db) => read(db, Statement(sql))).rows;
    void restart() {
      store.close();
      store = Store(root.path);
    }

    test(
      'row editing leaves untouched integer, empty and NULL typed across restore',
      () {
        apply(
          'CREATE TABLE labs(id INTEGER PRIMARY KEY,note TEXT,points BLOB,a TEXT,b TEXT)',
        );
        apply("INSERT INTO labs VALUES(1,'before',42,NULL,'')");
        final form = RowEdit(
          tables().single,
          rows('SELECT * FROM labs').single,
        );
        expect(form.build(), isNull);
        form.values[1] = 'after';
        final plan = form.build()!;
        expect(plan.bindings.single, ['after', 1]);
        expect(plan.sql, isNot(contains('points')));
        store.apply(store.submit(pid, plan) as Review);
        restart();
        const sql = 'SELECT note,points,typeof(points),a,b FROM labs';
        expect(rows(sql).single, ['after', 42, 'integer', null, '']);
        final file = store.withDb(pid, (db) => exportData(db, 'backup'));
        pid = restore(store, 'Copy', file);
        expect(rows(sql).single, ['after', 42, 'integer', null, '']);
      },
    );

    test('automatic keys only for a true integer rowid alias', () {
      apply('CREATE TABLE a(id INTEGER PRIMARY KEY)');
      apply('CREATE TABLE b(code TEXT PRIMARY KEY)');
      apply('CREATE TABLE c(x INTEGER,y INTEGER,PRIMARY KEY(x,y))');
      apply('CREATE TABLE d(id INTEGER PRIMARY KEY DESC)');
      final data = tables();
      expect(data.first.primary!.autoKey, isTrue);
      for (final t in data.skip(1)) {
        expect(t.fields.any((f) => f.autoKey), isFalse);
        expect(RowEdit(t, null).build, throwsA(isA<Problem>()));
      }
    });

    test(
      'builder filters preserve text and keep edits isolated until accepted',
      () {
        apply('CREATE TABLE ids(id INTEGER PRIMARY KEY, code TEXT)');
        apply("INSERT INTO ids VALUES (1,'001')");
        apply("INSERT INTO ids VALUES (2,'1')");
        final q = Query(tables())
          ..filter = 's.code'
          ..value = '001';
        expect(rows(q.sql).single, [1, '001']);
        final copy = Query.copy(q);
        for (final text in [' 1 ', "O'Brien", '1e3', '', 'বাংলা', '001']) {
          copy.value = text;
          expect(copy.sql, contains(literal(text)));
        }
        copy.selected.add('s.id');
        copy.filter = 's.id';
        copy.value = 'Infinity';
        expect(() => copy.sql, throwsA(isA<Problem>()));
        expect(q.filter, 's.code');
        expect(q.selected, isEmpty);
        copy.operator = 'IS NULL';
        expect(copy.sql, contains('IS NULL'));
      },
    );

    test('unique foreign keys, optional links and mixed-case key spelling', () {
      apply('CREATE TABLE parents(id INTEGER PRIMARY KEY)');
      apply(
        'CREATE TABLE tasks(id INTEGER PRIMARY KEY,pid INTEGER UNIQUE REFERENCES parents(ID))',
      );
      apply(
        'CREATE TABLE jobs(id INTEGER PRIMARY KEY,pid INTEGER NOT NULL REFERENCES parents(id))',
      );
      final data = tables();
      final optional = data[1].getField('pid');
      expect(optional.parentRange, '0..1');
      expect(optional.childRange, '0..1');
      expect(data[2].getField('pid').parentRange, '1');
      expect(data[2].getField('pid').childRange, '0..N');
      expect(Query(data).left, 'id');
    });

    test('quoted markers are text and actual comments stay restricted', () {
      apply('CREATE TABLE notes(id INTEGER PRIMARY KEY,body TEXT)');
      apply("INSERT INTO notes VALUES(1,'A--B /* inside */')");
      expect(rows('SELECT body FROM notes').single.single, 'A--B /* inside */');
      expect(
        () => review('DELETE FROM notes /* WHERE id=1 */'),
        throwsA(isA<Problem>()),
      );
    });

    for (final verb in ['drop', 'alter', 'link']) {
      test('$verb expires when a row beyond the sample changes', () {
        apply('CREATE TABLE parent(id INTEGER PRIMARY KEY)');
        apply('INSERT INTO parent VALUES(1)');
        apply(
          'CREATE TABLE items(id INTEGER PRIMARY KEY,note TEXT,pid INTEGER)',
        );
        for (var i = 1; i <= 6; i++) {
          apply("INSERT INTO items VALUES($i,'before',1)");
        }
        final approval = switch (verb) {
          'drop' => review('DROP TABLE items'),
          'alter' => review('ALTER TABLE items ADD COLUMN x TEXT'),
          _ =>
            store.submit(
                  pid,
                  store.withDb(
                    pid,
                    (db) => connect(db, ['items', 'pid', 'parent', 'id']),
                  ),
                )
                as Review,
        };
        store.withDb(
          pid,
          (db) => db.execute("UPDATE items SET note='new' WHERE id=6"),
        );
        expect(() => store.apply(approval), throwsA(isA<Problem>()));
        expect(rows('SELECT note FROM items WHERE id=6').single.single, 'new');
        expect(tables().last.fields.length, 3);
        expect(tables().last.getField('pid').parent, isNull);
      });
    }

    test(
      'missing receipt under a live writer waits, then proven rollback is usable once',
      () {
        apply('CREATE TABLE n(id INTEGER PRIMARY KEY,v INTEGER)');
        apply('INSERT INTO n VALUES(1,92)');
        final r = review('UPDATE n SET v=95 WHERE id=1');
        final writer = store.open(pid);
        try {
          writer.execute('BEGIN IMMEDIATE');
          store.record(
            pid,
            Attempt(r.id, r.plan.source, summary: r.summary),
            pending: r.signature,
            baseRevision: r.revision,
          );
          writer.execute(r.plan.sql);
          expect(store.home()['diagnostic'], isNotNull);
        } finally {
          writer.close();
        }
        restart();
        expect(store.home()['diagnostic'], isNull);
        expect(rows('SELECT v FROM n').single.single, 92);
        expect(store.history(pid).first.error, contains('Interrupted'));
        final activity =
            Job(root.path, 'activity', pid, {}, 0).run() as Map<String, int>;
        expect(activity.values.fold<int>(0, (a, b) => a + b), 2);
        expect(store.home()['diagnostic'], isNull);
        expect(store.history(pid).where((a) => a.id == r.id).length, 1);
        apply('UPDATE n SET v=94 WHERE id=1');
        expect(rows('SELECT v FROM n').single.single, 94);
      },
    );

    test('a malformed receipt table never proves rollback', () {
      final r = review('CREATE TABLE demo(id INTEGER PRIMARY KEY)');
      store.record(
        pid,
        Attempt(r.id, r.plan.source),
        pending: r.signature,
        baseRevision: r.revision,
      );
      store.withDb(
        pid,
        (db) => db.execute(
          'DROP TABLE _orbit_receipts; CREATE TABLE _orbit_receipts(id TEXT, rev INTEGER, signature TEXT);',
        ),
      );
      expect(store.home()['diagnostic'], contains('Unverified'));
      expect(
        store.cat.select('SELECT id FROM attempt WHERE pending IS NOT NULL'),
        hasLength(1),
      );
    });

    test('an unknown legacy write and conflicting baseline stay protected', () {
      store.record(pid, Attempt(uid(), 'unknown'), pending: 'unknown');
      expect(store.home()['diagnostic'], contains('Unverified'));
      pid = store.create('Other');
      store.record(
        pid,
        Attempt(uid(), 'different revision'),
        pending: 'other',
        baseRevision: 7,
      );
      expect(store.home()['diagnostic'], contains('Unverified'));
    });

    test('commit acknowledgement loss is reconciled exactly once', () {
      apply('CREATE TABLE n(id INTEGER PRIMARY KEY)');
      final approval = review('INSERT INTO n VALUES(1)');
      expect(
        () =>
            store.apply(approval, afterCommit: () => throw StateError('lost')),
        throwsStateError,
      );
      restart();
      expect(store.home()['diagnostic'], isNull);
      expect(rows('SELECT count(*) FROM n').single.single, 1);
      expect(store.history(pid).where((a) => a.id == approval.id).length, 1);
      expect(() => store.apply(approval), throwsA(isA<Problem>()));
    });

    test(
      'file jobs complete after restart and failed restores leave no new stage',
      () {
        final live = File(store.path(pid));
        live.renameSync('${live.path}.staging');
        store.cat.execute("INSERT INTO file_job VALUES(?,'publish',0)", [pid]);
        restart();
        expect(store.home()['diagnostic'], isNull);
        expect(live.existsSync(), isTrue);
        expect(
          () =>
              store.create('Bad', load: (_) => throw const Problem('invalid')),
          throwsA(isA<Problem>()),
        );
        expect(
          root.listSync().where((e) => e.path.endsWith('.staging')),
          isEmpty,
        );
        final old = pid;
        pid = store.create('Next');
        transaction(store.cat, () {
          store.cat.execute('DELETE FROM project WHERE id=?', [old]);
          store.cat.execute("INSERT INTO file_job VALUES(?,'remove',0)", [old]);
        });
        restart();
        expect(store.home()['pendingFiles'], 0);
        expect(live.existsSync(), isFalse);
      },
    );

    test(
      'migrates v1 catalog with exact draft, selected project and bookmark',
      () {
        store.state(pid, {'draft': 'SELECT 001', 'start': 3});
        store.submit(pid, Statement('SELECT 4'));
        store.cat.execute('UPDATE attempt SET saved=1');
        // Recreate only the catalog layout in this test-owned fixture.
        store.cat.execute('''
DROP TRIGGER count_attempt;
DROP TRIGGER count_receipt;
DROP TABLE chat;
DROP INDEX by_chat;
DROP TABLE activity;
ALTER TABLE attempt DROP COLUMN chat_id;
ALTER TABLE attempt DROP COLUMN db_name;
ALTER TABLE attempt DROP COLUMN counts;
DROP TABLE file_job;
ALTER TABLE attempt DROP COLUMN rolled_back;
ALTER TABLE attempt DROP COLUMN base_rev;
PRAGMA user_version=1;
''');
        restart();
        expect(store.cat.userVersion, 3);
        store.chatId = pid;
        final home = store.home();
        expect(home['project']['id'], pid);
        expect(home['state']['draft'], 'SELECT 001');
        expect(
          store.history(pid, saved: true).single.result!.rows.single.single,
          4,
        );
      },
    );

    test('legacy backup, oversized backup and invalid ORB2 offsets', () {
      final body = utf8.encode(
        '[{"name":"t","definition":"CREATE TABLE t(id INTEGER)","rows":[[1]]}]',
      );
      final legacy = Uint8List.fromList([
        ...ascii.encode('ORB1'),
        0,
        0,
        0,
        40,
        ...sha256.convert(body).bytes,
        ...body,
      ]);
      pid = restore(store, 'Legacy', legacy);
      expect(rows('SELECT * FROM t').single.single, 1);
      expect(
        () => restore(store, 'Large', Uint8List(maxBackup + 1)),
        throwsA(isA<Problem>()),
      );
      final file = store.withDb(pid, (db) => exportData(db, 'backup'));
      file[7] = 44;
      expect(() => restore(store, 'Broken', file), throwsA(isA<Problem>()));
    });

    test('a valid backup over four MiB restores with all rows intact', () {
      apply('CREATE TABLE pages(id INTEGER PRIMARY KEY,body TEXT)');
      store.withDb(
        pid,
        (db) => transaction(db, () {
          final text = 'x' * 48000;
          for (var i = 0; i < 92; i++) {
            db.execute('INSERT INTO pages VALUES(?,?)', [i, text]);
          }
        }),
      );
      final data = store.withDb(pid, (db) => exportData(db, 'backup'));
      expect(data.length, greaterThan(maxFile));
      expect(data.length, lessThan(maxBackup));
      pid = restore(store, 'Long', data);
      expect(rows('SELECT count(*),sum(length(body)) FROM pages').single, [
        92,
        4416000,
      ]);
    });

    test(
      'calendar aligns Monday, Sunday, year boundaries and future cells',
      () {
        final dates = calendarCells(DateTime(2027, 1, 1));
        expect(dates[11], DateTime(2026, 12, 28));
        expect(dates[11 + 4 * 12], DateTime(2027, 1, 1));
        expect(dates.last, isNull);
        expect(dates.first!.weekday, DateTime.monday);
        expect(dates[72]!.weekday, DateTime.sunday);
      },
    );

    test('joined alias uses text affinity for LIKE, NULL and exact numerals', () {
      apply('CREATE TABLE parent(id INTEGER PRIMARY KEY,code INTEGER)');
      apply(
        'CREATE TABLE child(id INTEGER PRIMARY KEY,pid INTEGER REFERENCES parent(id),code TEXT)',
      );
      apply('INSERT INTO parent VALUES(1,1000)');
      const strings = ['1', '001', ' 1 ', "O'Brien", '1e3', '', '東京'];
      for (final (i, text) in strings.indexed) {
        apply('INSERT INTO child VALUES(${i + 1},1,${literal(text)})');
      }
      apply('INSERT INTO child VALUES(8,1,NULL)');
      final q = Query(tables())..filter = 'r.code';
      q.selected.add('r.code');
      for (final text in strings) {
        q.value = text;
        expect(rows(q.sql).single.single, text);
      }
      q
        ..operator = 'LIKE'
        ..value = '00%';
      expect(rows(q.sql).single.single, '001');
      q.operator = 'IS NULL';
      expect(rows(q.sql).single.single, isNull);
      q
        ..operator = '='
        ..filter = 's.code'
        ..value = '1e3';
      expect(rows(q.sql).length, 8);
      q.value = '1e500';
      expect(() => q.sql, throwsA(isA<Problem>()));
    });

    test(
      'unverified publish, journal and wrong identity keep their files and intent',
      () {
        final file = File(store.path(pid));
        final journal = File('${file.path}.staging-journal')
          ..writeAsStringSync('synthetic journal');
        store.cat.execute("INSERT INTO file_job VALUES(?,'publish',0)", [pid]);
        restart();
        expect(store.home()['pendingFiles'], 1);
        expect(journal.readAsStringSync(), 'synthetic journal');
        journal.renameSync('${journal.path}.held');
        store.withDb(
          pid,
          (db) => db.execute('UPDATE _orbit_identity SET id=?', [uid()]),
        );
        restart();
        expect(store.home()['pendingFiles'], 1);
        expect(file.existsSync(), isTrue);
        expect(() => store.open(pid), throwsA(isA<Problem>()));
        expect(store.cat.select('SELECT * FROM file_job'), hasLength(1));
      },
    );

    test(
      'missing or conflicting receipt after a commit never clears pending',
      () {
        apply('CREATE TABLE t(id INTEGER PRIMARY KEY)');
        final a = review('INSERT INTO t VALUES(1)');
        expect(
          () => store.apply(a, afterCommit: () => throw StateError('lost')),
          throwsStateError,
        );
        store.withDb(
          pid,
          (db) => db.execute(
            'UPDATE _orbit_receipts SET signature=? WHERE id=?',
            ['a' * 64, a.id],
          ),
        );
        expect(store.home()['diagnostic'], contains('Unverified'));
        store.withDb(
          pid,
          (db) => db.execute('DELETE FROM _orbit_receipts WHERE id=?', [a.id]),
        );
        restart();
        expect(store.home()['diagnostic'], contains('Unverified'));
        expect(
          store.cat.select('SELECT id FROM attempt WHERE pending IS NOT NULL'),
          hasLength(1),
        );
        expect(rows('SELECT count(*) FROM t').single.single, 1);
      },
    );

    test(
      'interrupted publication and removal after filesystem step are idempotent',
      () {
        final existing = pid;
        final f = File(store.path(pid));
        store.cat.execute("INSERT INTO file_job VALUES(?,'publish',0)", [pid]);
        restart();
        expect(store.home()['pendingFiles'], 0);
        expect(f.existsSync(), isTrue);
        pid = store.create('Next');
        transaction(store.cat, () {
          store.cat.execute('DELETE FROM project WHERE id=?', [existing]);
          store.cat.execute("INSERT INTO file_job VALUES(?,'remove',0)", [
            existing,
          ]);
        });
        f.deleteSync();
        restart();
        expect(store.home()['pendingFiles'], 0);
        expect(store.home()['project']['id'], pid);
        expect(f.existsSync(), isFalse);
      },
    );

    test(
      'reject malformed ORB2 records even with matching digest, preserving source',
      () {
        apply('CREATE TABLE t(id INTEGER PRIMARY KEY)');
        apply('INSERT INTO t VALUES(7)');
        final ok = store.withDb(pid, (db) => exportData(db, 'backup'));
        final text = utf8.decode(ok.sublist(40));
        for (final bad in [
          '$text[]\n',
          text.replaceFirst('[7]', '[7,8]'),
          text.replaceFirst('[7]', '[null,7]'),
          text.substring(0, text.length - 1),
        ]) {
          final bytes = utf8.encode(bad);
          final data = Uint8List.fromList([
            ...ok.take(8),
            ...sha256.convert(bytes).bytes,
            ...bytes,
          ]);
          expect(() => restore(store, 'Broken', data), throwsA(isA<Problem>()));
        }
        expect(store.projects(), hasLength(1));
        expect(rows('SELECT id FROM t').single.single, 7);
      },
    );

    test('1,000 real snapshots page without overlap or omissions', () {
      final watch = Stopwatch()..start();
      transaction(store.cat, () {
        for (var i = 0; i < 1000; i++) {
          store.record(
            pid,
            Attempt(
              uid(),
              'SELECT $i',
              result: Grid(
                ['n'],
                [
                  [i],
                ],
              ),
            ),
          );
        }
      });
      final seedMs = watch.elapsedMilliseconds;
      watch.reset();
      final result = <Object?>[];
      final samples = <int>[];
      for (var i = 0; i < 1000; i += 20) {
        final start = watch.elapsedMicroseconds;
        final page = store.history(pid, offset: i);
        samples.add(watch.elapsedMicroseconds - start);
        result.addAll(page.map((a) => a.result!.rows.single.single));
      }
      expect(result, List.generate(1000, (i) => 999 - i));
      // ignore: avoid_print
      print(
        'Seed 1000 snapshots ${seedMs}ms. All 50 pages in us ${samples.join(",")}',
      );
    });

    test('operation records cannot become runnable SQL after storage', () {
      final statement = Statement(
        'INSERT INTO a VALUES(?)',
        bindings: [
          [1],
          [2],
        ],
      );
      store.record(pid, Attempt(uid(), statement.source, kind: statement.kind));
      expect(store.history(pid).first.reusable, isFalse);
    });
  });
}
