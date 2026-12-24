import 'support/school.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/data/catalog.dart';
import 'support/fix1/transfer.dart';
import 'package:orbit/domain/models.dart';
import 'support/fix1/query.dart';
import 'package:orbit/engine/schema.dart';
import 'package:orbit/engine/execution.dart';
import 'package:sqlite3/sqlite3.dart';

void main() =>
    registerStorage(File('test/fixtures/school.sql').readAsStringSync());

void registerStorage(String seed) {
  late Directory dir;
  late String id;
  late Store s;
  setUp(() {
    dir = Directory.systemTemp.createTempSync();
    s = Store(dir.path);
    id = school(s, seed);
  });
  tearDown(() {
    s.close();
    dir.deleteSync(recursive: true);
  });
  Review pending(String sql) => s.submit(id, Statement(sql)) as Review;
  void write(String sql) => s.apply(pending(sql));
  Grid query(String sql) => s.withDb(id, (db) => read(db, Statement(sql)));

  test(
    'stable identity, archive, restore, duplicate names, table rename and drop',
    () {
      final original = id;
      final snapshot = s.history(id).single;
      expect(() => s.create('\u200b\u200e'), throwsA(isA<Problem>()));
      expect(() => s.create('school'), throwsA(isA<Problem>()));
      s.manage(id, 'rename', 'স্কুল');
      id = s.create('Empty');
      s.manage(original, 'archive');
      s.manage(original, 'restore');
      expect(s.history(original).single.id, snapshot.id);
      write('CREATE TABLE a(id INTEGER PRIMARY KEY, label TEXT UNIQUE)');
      write('ALTER TABLE a RENAME TO b');
      expect(query('SELECT * FROM b').columns, ['id', 'label']);
      write('DROP TABLE b');
      expect(s.withDb(id, schema), isEmpty);
      s.manage(id, 'archive');
      expect(s.home()['diagnostic'], contains('archived'));
      expect(s.home(select: original)['project']['id'], original);
      s.manage(id, 'delete');
      expect(s.projects().single['id'], original);
    },
  );
  test(
    'CSV appends are atomic, including a failed duplicate after row one',
    () {
      final students = s.withDb(id, schema).first;
      final bad = parseCsv(utf8.encode('id,name\n8,A\n1,B\n'));
      expect(
        () => s.submit(id, importCsv(students, bad, ['id', 'name'])),
        throwsA(isA<Problem>()),
      );
      expect(query('SELECT id FROM students WHERE id=8').rows, isEmpty);
      final good = parseCsv(utf8.encode('id,name\n8,"Lee, J"\n9,"Rae"\n'));
      final review =
          s.submit(id, importCsv(students, good, ['id', 'name'])) as Review;
      expect(review.affected, 2);
      s.apply(review);
      expect(
        query('SELECT name FROM students WHERE id=8').rows.single.single,
        'Lee, J',
      );
    },
  );
  test(
    'approval fingerprint includes data even if an outside edit skips the revision',
    () {
      final review = pending('UPDATE scores SET marks=95 WHERE id=2');
      s.withDb(id, (db) => db.execute('UPDATE scores SET marks=94 WHERE id=2'));
      expect(() => s.apply(review), throwsA(isA<Problem>()));
      expect(
        query('SELECT marks FROM scores WHERE id=2').rows.single.single,
        94,
      );
    },
  );
  const update = 'UPDATE scores SET marks=95 WHERE id=2';
  const check = 'SELECT marks FROM scores WHERE id=2';
  test(
    'School JOIN, editable draft, no implicit run, snapshot and duplicate approval',
    () {
      expect(query(leftLesson).rows.length, 4);
      expect(query(innerLesson).rows.length, 3);
      final review = pending(update);
      expect(review.affected, 1);
      expect(query(check).rows.single.single, 92);
      s.apply(review);
      expect(query(check).rows.single.single, 95);
      expect(() => s.apply(review), throwsA(isA<Problem>()));
      expect(s.history(id).last.result!.rows[2][1], 92);
      expect(
        () => s.submit(id, Statement('SELECT missing')),
        throwsA(isA<Problem>()),
      );
      s.state(id, {
        'draft': 'SELECT অন্য',
        'design': true,
        'start': 6,
        'scroll': 17,
      });
      s.close();
      s = Store(dir.path);
      expect(s.home()['state']['draft'], 'SELECT অন্য');
      expect(s.history(id).first.sql, 'SELECT missing');
      expect(s.history(id).length, 3);
    },
  );
  test(
    'Library linked tables, FK after reopen, rename, builder parity and isolation',
    () {
      id = s.create('Library');
      write('CREATE TABLE books (id INTEGER PRIMARY KEY)');
      write('ALTER TABLE books ADD COLUMN title TEXT');
      write('CREATE TABLE loans (id INTEGER PRIMARY KEY, book_id INTEGER)');
      write("INSERT INTO books VALUES (1,'Matilda')");
      write('INSERT INTO loans VALUES (1,1)');
      final plan = s.withDb(
        id,
        (db) => connect(db, ['loans', 'book_id', 'books', 'id']),
      );
      s.apply(s.submit(id, plan) as Review);
      write('ALTER TABLE books RENAME COLUMN title TO label');
      s.close();
      s = Store(dir.path);
      expect(
        () => pending('INSERT INTO loans VALUES (2,9)'),
        throwsA(isA<Problem>()),
      );
      expect(() => pending('DROP TABLE books'), throwsA(isA<Problem>()));
      final builder = Query(s.withDb(id, schema))..mode = 'INNER';
      builder.selected.addAll(['s.label', 'r.book_id']);
      expect(
        query(builder.sql).rows,
        query(
          'SELECT label,book_id FROM books JOIN loans ON books.id=loans.book_id',
        ).rows,
      );
      final other = s.create('Other');
      final first = id;
      id = other;
      write('CREATE TABLE books(id INTEGER PRIMARY KEY)');
      expect(query('SELECT * FROM books').rows, isEmpty);
      id = first;
      expect(query('SELECT * FROM books').rows.length, 1);
    },
  );
  test('failed orphan migration preserves original table', () {
    write('CREATE TABLE notes(id INTEGER PRIMARY KEY, student INTEGER)');
    write('INSERT INTO notes VALUES (1,99)');
    expect(
      () => s.withDb(
        id,
        (db) => connect(db, ['notes', 'student', 'students', 'id']),
      ),
      throwsA(
        isA<Problem>().having(
          (e) => e.message,
          'missing parent',
          contains('no matching'),
        ),
      ),
    );
    expect(query('SELECT student FROM notes').rows.single.single, 99);
    expect(s.withDb(id, schema).last.fields.last.parent, isNull);
  });
  test('policy blocks unsafe or internal effects', () {
    for (final sql in [
      'UPDATE scores SET marks=2',
      'DELETE FROM students /* WHERE id=1 */',
      'SELECT 1; SELECT 2',
      'ATTACH DATABASE x AS y',
      'BEGIN',
      'PRAGMA user_version',
      'SELECT * FROM _orbit_receipts',
      'SELECT * FROM "_orbit_identity"',
      'SELECT * FROM sqlite_schema',
      'SELECT * FROM students JOIN _orbit_identity',
      'SELECT load_extension(1)',
      'SELECT * FROM pragma_table_list',
      'DROP TABLE students',
      'UPDATE scores SET marks=random() WHERE id=1',
      'CREATE TABLE a AS SELECT * FROM scores',
      'INSERT INTO scores VALUES(5,1,1),(6,2,2)',
    ]) {
      expect(
        () => s.submit(id, Statement(sql)),
        throwsA(isA<Problem>()),
        reason: sql,
      );
    }
    expect(query(check).rows.single.single, 92);
  });
  test('all 1000 targets, 100 preview, 1000 history entries', () {
    final watch = Stopwatch()..start();
    write('CREATE TABLE n (id INTEGER PRIMARY KEY, v INTEGER)');
    s.withDb(
      id,
      (db) => db.execute(
        'WITH RECURSIVE seq(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM seq WHERE i<1000) INSERT INTO n SELECT i,i FROM seq',
      ),
    );
    final preview = query('SELECT * FROM n ORDER BY v DESC');
    expect(preview.more, true);
    expect(preview.rows.length, 100);
    final review = pending('UPDATE n SET v=0 WHERE id>0');
    expect(review.affected, 1000);
    s.apply(review);
    expect(query('SELECT count(*) FROM n WHERE v=0').rows.single.single, 1000);
    transaction(s.cat, () {
      for (var i = 0; i < 1000; i++) {
        s.record(
          id,
          Attempt(
            uid(),
            'SELECT 1',
            result: Grid(
              ['1'],
              [
                [1],
              ],
            ),
          ),
        );
      }
    });
    expect(s.history(id, offset: 980).length, 20);
    // ignore: avoid_print
    print(
      '${Platform.operatingSystem} 1000 targets + 1000 history seed and final page ${watch.elapsedMilliseconds} ms',
    );
  });
  test('lost acknowledgement, unknown receipt, stale revision and project', () {
    final a = pending(update);
    final other = s.create('Other');
    expect(() => s.apply(a), throwsA(isA<Problem>()));
    s.activate(id);
    expect(
      () => s.apply(a, afterCommit: () => throw StateError('injected')),
      throwsStateError,
    );
    expect(s.history(id).length, 1);
    expect(s.home()['diagnostic'], isNull);
    expect(s.history(id).length, 2);
    expect(() => s.apply(a), throwsA(isA<Problem>()));
    expect(query(check).rows.single.single, 95);
    s.record(id, Attempt(uid(), update), pending: 'unknown');
    expect(s.home()['diagnostic'], contains('Unverified'));
    expect(other, isNot(id));
  });
  test('real rollback, locked file, missing file and simulated full disk', () {
    final db = s.open(id);
    db.execute('BEGIN IMMEDIATE;UPDATE scores SET marks=70 WHERE id=2');
    expect(() => s.apply(pending(update)), throwsA(isA<SqliteException>()));
    db.close();
    expect(query(check).rows.single.single, 92);
    s.cat.execute('PRAGMA max_page_count=1');
    expect(
      () => s.state(id, {'draft': 'x' * 90000}),
      throwsA(isA<SqliteException>().having((e) => e.resultCode, 'FULL', 13)),
    );
    final f = File(s.path(id));
    f.renameSync('${f.path}.moved');
    expect(() => s.open(id), throwsA(isA<Problem>()));
    expect(f.existsSync(), false);
    expect(
      failure(
        SqliteException(extendedResultCode: 776, message: 'injected'),
      ).message,
      contains('journal'),
    );
  });
  test(
    'backup round trip, invalid header, length, checksum, SQL and CSV exports',
    () {
      final data = s.withDb(id, (db) => exportData(db, 'backup'));
      final copy = restore(s, 'Recovered', data);
      expect(copy, isNot(id));
      expect(
        s.withDb(copy, (db) => read(db, Statement(leftLesson))).rows,
        query(leftLesson).rows,
      );
      for (final at in [0, 7, 8, 41]) {
        final bad = Uint8List.fromList(data);
        bad[at] ^= 1;
        expect(() => restore(s, 'Corrupt', bad), throwsA(isA<Problem>()));
      }
      expect(() => restore(s, 'School', data), throwsA(isA<Problem>()));
      expect(
        () => restore(s, 'Too big', Uint8List(maxFile + 1)),
        throwsA(isA<Problem>()),
      );
      expect(query(check).rows.single.single, 92);
      expect(
        utf8.decode(s.withDb(id, (db) => exportData(db, 'sql'))),
        isNot(contains('_orbit')),
      );
      expect(csvField(' =1+2'), contains("' ="));
      final grid = parseCsv(
        utf8.encode('a,b,c,d\r\n"দিয়া, A","""",\\N,""\r\n'),
      );
      expect(grid.rows.single, ['দিয়া, A', '"', null, '']);
      expect(
        () => parseCsv(utf8.encode('a,b\n"missing')),
        throwsA(isA<Problem>()),
      );
      expect(() => parseCsv(utf8.encode('a,b\n1')), throwsA(isA<Problem>()));
    },
  );
}
