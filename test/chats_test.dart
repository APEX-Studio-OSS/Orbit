import 'dart:io';
import 'support/fix4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/data/reset.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/domain/commands.dart';
import 'package:orbit/domain/error_help.dart';
import 'package:orbit/engine/schema.dart';
import 'package:sqlite3/sqlite3.dart';

void main() => registerChats();
void registerChats() {
  group('Chat lifecycle', () {
    late Directory root;
    late Store db;
    late String a, chat;
    setUp(() {
      root = Directory.systemTemp.createTempSync('chat-');
      db = Store(root.path);
      expect(db.projects(), isEmpty);
      expect(db.home()['diagnostic'], isNull);
      a = db.create('Archive A');
      chat = uid();
      db.chatId = chat;
    });
    tearDown(() {
      db.close();
      root.deleteSync(recursive: true);
    });
    Object send(String id, String sql) => db.submit(id, Statement(sql));
    void write(String id, String sql) => db.apply(send(id, sql) as Review);
    Object? value(String id, String sql) =>
        (send(id, sql) as Attempt).result!.rows.first.first;
    test(
      'six exact commands, quoted Unicode, duplicate and invalid targets',
      () {
        final request = uid();
        const sql = 'create DATABASE "रिकॉर्ड B";';
        expect(
          db.submit(a, Statement(sql), attempt: request),
          isA<CatalogCommand>(),
        );
        expect(db.projects(), hasLength(1));
        final b = db.createReviewed(a, sql, request);
        expect(db.preference('active'), a);
        expect(value(a, ' SELECT database ( ) ; '), 'Archive A');
        expect(
          (send(a, 'SHOW DATABASES') as Attempt).result!.rows,
          equals([
            ['Archive A', 'Yes'],
            ['रिकॉर्ड B', ''],
          ]),
        );
        expect(() => send(a, sql), throwsA(isA<Problem>()));
        for (final bad in [
          'USE Missing',
          'USE "x"; SELECT 9',
          'SHOW DATABASES;;',
          'SHOW TABLES extra',
          'SELECT DATABASE();DROP TABLE a',
          'CREATE DATABASE test;DELETE FROM x',
          'USE "broken',
          'USE "  "',
        ]) {
          expect(() => send(a, bad), throwsA(isA<Problem>()), reason: bad);
          expect(db.preference('active'), a);
        }
        send(a, 'UsE "रिकॉर्ड B";');
        expect(db.preference('active'), b);
        expect(db.history(b).first.summary, 'Switched to रिकॉर्ड B');
        write(
          b,
          'CREATE TABLE books(id INTEGER PRIMARY KEY,title TEXT NOT NULL)',
        );
        expect(value(b, 'SHOW TABLES'), 'books');
        final details = (send(b, 'DESCRIBE books;') as Attempt).result!.rows;
        expect(details.first, ['id', 'INTEGER', 'PK', 'No', null, null]);
        expect(value(b, "SELECT 'USE A; DROP TABLE x'"), 'USE A; DROP TABLE x');
      },
    );
    test(
      'mixed chat and draft keep UUID, immutable labels and snapshots across switches',
      () {
        final b = db.create('B', select: false);
        for (final id in [a, b]) {
          if (id == b) db.switchTo(a, b);
          write(id, 'CREATE TABLE items(id INTEGER PRIMARY KEY)');
          write(id, 'INSERT INTO items VALUES (${id == a ? 7 : 9})');
          expect(value(id, 'SELECT id FROM items'), id == a ? 7 : 9);
        }
        db.state(b, {'draft': 'SELECT 8', 'draftTarget': a});
        db.manage(b, 'rename', 'Archive B');
        db.chatId = uid();
        expect(db.home()['history'], isEmpty);
        db.state(b, {'draft': '   '});
        expect(db.recent(), hasLength(1));
        db.chatId = chat;
        final reopened = db.home(reopen: true);
        expect(reopened['state']['draftTarget'], b);
        expect(reopened['state']['parkedSql'][a]['draft'], 'SELECT 8');
        expect(reopened['state']['draft'], isNull);
        final rows = db.history(b);
        expect(rows.first.databaseName, 'B');
        expect(rows.first.databaseId, b);
        expect(rows.first.result!.rows.single.single, 9);
        expect(rows.where((r) => r.kind == 'switch'), hasLength(1));
        expect(rows.last.databaseId, a);
        expect(db.activity().values.single, 6);
        db.clearCompleted(a);
        expect(db.history(b).every((r) => r.databaseId == b), isTrue);
        expect(db.recent(search: 'VALUES (7)'), isEmpty);
        expect(db.recent(search: 'VALUES (9)'), hasLength(1));
        expect(db.activity().values.single, 6);
        db.clearCompleted(null);
        db.close();
        db = Store(root.path)..chatId = chat;
        expect(db.activity().values.single, 6);
        expect(db.history(b).single.kind, 'switch');
        expect(db.recent().single['title'], 'Query In Archive A');
        expect(
          db.home(reopen: true)['state']['parkedSql'][a]['draft'],
          'SELECT 8',
        );
        expect(value(b, 'SELECT id FROM items'), 9);
      },
    );
    test(
      'archive, deletion and same name recreation never retarget history',
      () {
        expect(value(a, "SELECT 'private value'"), 'private value');
        expect(db.recent().single['title'], isNot(contains('private')));
        db.manage(a, 'archive');
        expect(db.home(reopen: true)['diagnostic'], isNotNull);
        db.manage(a, 'delete');
        final b = db.create('Archive A');
        expect(b, isNot(a));
        expect(db.home(reopen: true)['project']['id'], a);
        expect(db.history(a).single.databaseName, 'Archive A');
        expect(() => send(b, 'SELECT 1'), throwsA(isA<Problem>()));
        db.switchTo(a, b);
        expect(value(b, 'SELECT DATABASE()'), 'Archive A');
      },
    );
    test('approvals cannot cross chats or changes to schema', () {
      final review = send(a, 'CREATE TABLE data(id INTEGER)') as Review;
      db.chatId = uid();
      expect(() => db.apply(review), throwsA(isA<Problem>()));
      db.chatId = chat;
      db.apply(review);
      final change = send(a, 'INSERT INTO data VALUES (1)') as Review;
      db.withDb(a, (d) => d.execute('ALTER TABLE data ADD COLUMN info TEXT'));
      expect(() => db.apply(change), throwsA(anything));
      expect(value(a, 'SELECT count(*) FROM data'), 0);
    });
    test(
      'unknown table offers a safe editable correction without touching literals',
      () {
        write(a, 'CREATE TABLE students(id INTEGER PRIMARY KEY)');
        const sql = "SELECT 'studnts' FROM studnts";
        expect(() => send(a, sql), throwsA(isA<Problem>()));
        final error = db.history(a).first;
        expect(error.error, 'no such table: studnts');
        final tables = db.withDb(a, schema);
        expect(
          explain(error, tables).suggestion,
          '''SELECT 'studnts' FROM "students"''',
        );
        expect(explain(error, []).suggestion, isNull);
        expect(
          explain(
            Attempt('', 'DELETE FROM studnts', error: error.error),
            tables,
          ).suggestion,
          isNull,
        );
        for (final message in [
          'syntax error',
          'ambiguous column',
          'UNIQUE constraint failed',
          'NOT NULL constraint failed',
          'CHECK constraint failed',
          'FOREIGN KEY constraint failed',
          'too many levels',
          'unrecognized',
        ]) {
          final help = explain(Attempt('', 'SELECT 1', error: message), tables);
          expect(help.guidance, isNotEmpty);
          expect(help.suggestion, isNull);
        }
        expect(db.history(a), hasLength(2));
      },
    );
    test(
      'interrupted full reset resumes once, excludes unrelated files and new work',
      () {
        db.create('Archive');
        db.manage(a, 'archive');
        db.prefer('avatar', 'private');
        db.state(a, {'draft': 'not for export'});
        db.close();
        final keep = File('${root.path}/export.orbit')
          ..writeAsStringSync('preserve');
        final reset = LocalReset(root.path);
        expect(
          () => reset.confirm(
            interrupted: () => throw StateError('simulated exit'),
          ),
          throwsStateError,
        );
        expect(reset.marker.existsSync(), isTrue);
        db = Store(root.path);
        expect(db.projects(), isEmpty);
        expect(db.preference('avatar'), isNull);
        expect(db.activity(), isEmpty);
        expect(db.recent(), isEmpty);
        final next = db.create('New work');
        db.close();
        db = Store(root.path);
        expect(db.preference('active'), next);
        expect(keep.readAsStringSync(), 'preserve');
      },
    );
    test('interrupted v2 migration rolls back and backfills progress once', () {
      db.chatId = null;
      db.state(a, {
        'draft': 'SELECT 001',
        'positions': {
          'a': [1, 2],
        },
      });
      send(a, 'SELECT 8');
      db.cat.execute('UPDATE attempt SET saved=1');
      db.cat.execute('''
 DROP TRIGGER count_attempt;DROP TRIGGER count_receipt;DROP TABLE activity;DROP INDEX by_chat;DROP TABLE chat;
 ALTER TABLE attempt DROP COLUMN chat_id;ALTER TABLE attempt DROP COLUMN db_name;ALTER TABLE attempt DROP COLUMN counts;
 PRAGMA user_version=2;''');
      db.close();
      expect(
        () => openCatalog(
          root.path,
          beforePublish: () => throw StateError('stop'),
        ),
        throwsStateError,
      );
      final raw = sqlite3.open('${root.path}/catalog.db');
      expect(raw.userVersion, 2);
      expect(raw.select('SELECT * FROM attempt'), hasLength(1));
      raw.close();
      db = Store(root.path)..chatId = uid();
      expect(db.home()['history'], isEmpty);
      expect(db.recent(search: 'SELECT 8').single['id'], a);
      db.chatId = a;
      expect(db.home(reopen: true)['state']['draft'], 'SELECT 001');
      expect(db.history(a).single.saved, isTrue);
      db.close();
      db = Store(root.path);
      expect(db.activity().values.single, 1);
    });
  });
}
