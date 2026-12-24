import 'dart:convert';
import 'package:orbit/features/designer/draft_history.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/engine/execution.dart';

void main() {
  late Store db;
  late Directory dir;
  late String pid, owner;
  void apply(String sql) => db.apply(db.submit(pid, Statement(sql)) as Review);
  void reopen() {
    db.close();
    db = Store(dir.path)..chatId = owner;
  }

  List query(String sql) => db.withDb(
    pid,
    (d) => d.select(sql).map((r) => r.values.toList()).toList(),
  );
  Json stage(List<Json> changes) {
    final state = db.home(reopen: true);
    final draft = <String, dynamic>{
      'chat': owner,
      'pid': pid,
      'revision': state['revision'],
      'schema': state['schema'],
      'token': uid(),
      'done': 0,
      'ops': changes,
    };
    db.state(pid, {
      'canvases': {pid: draft},
      'draft': 'SELECT 901',
      'draftTarget': pid,
      'sessions': {
        pid: {
          'undo': {
            'School': ['prior'],
            'Books': ['pending'],
          },
        },
      },
    });
    return draft;
  }

  Json restored() => db.chatState(owner)['canvases'][pid];
  Json link() => {
    'id': uid(),
    'kind': 'link',
    'table': 'Books',
    'field': 'school',
    'ref': {'table': 'School', 'field': 'ID'},
  };
  setUp(() {
    dir = Directory.systemTemp.createTempSync('orbit-contract');
    db = Store(dir.path);
    pid = db.create('Arrow');
    owner = uid();
    db.chatId = owner;
    apply('CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT UNIQUE)');
    apply('CREATE TABLE Books(ID INTEGER PRIMARY KEY,school INTEGER)');
  });
  tearDown(() {
    db.close();
    dir.deleteSync(recursive: true);
  });

  DraftHistory<String> history(List<Json> edits) => DraftHistory((
    databaseId: pid,
    chatId: owner,
    draftId: uid(),
    schemaDigest: 'schema',
    databaseRevision: 0,
    generation: 0,
  ), snap(edits));

  Json stacks(DraftHistory<String> h) => {
    'snapshot': digest(h.value),
    ...h.encodeHistory(),
  };
  test(
    'A05 Redo-only origin changes owner durably and accepts exactly one save',
    () {
      apply("INSERT INTO School VALUES (1,'previous')");
      final op = <String, dynamic>{
        'id': uid(),
        'kind': 'update',
        'table': 'School',
        'rid': digest({'ID': 1, 'Name': 'previous'}),
        'key': {'ID': 1},
        'patch': {'Name': 'new'},
      };
      final base = stage([op])..remove('ops');
      final h = history([])
        ..change(snap([op]))
        ..undo();
      final state = db.chatState(owner)..remove('canvases');
      state['sessions'] = {
        pid: {
          'table': 'School',
          'origin': base,
          'undo': {'School': stacks(h)},
        },
      };
      db.state(pid, state);
      final old = owner;
      owner = db.deleteChat(old, db.chatScope(old)['stamp'])[pid]['id'];
      reopen();
      db.resumeDesign(pid, owner);
      reopen();
      final active = db.chatState(owner);
      final session = active['sessions'][pid];
      expect(session['origin']['chat'], owner);
      expect(session['origin']['token'], isNot(base['token']));
      final restoredHistory = history([])
        ..decodeHistory(session['undo']['School'])
        ..redo();
      final draft = <String, dynamic>{
        ...session['origin'] as Json,
        'ops': jsonDecode(restoredHistory.value)['ops'],
        'token': uid(),
      };
      active['canvases'] = {pid: draft};
      db.state(pid, active);
      expect(
        () => db.reviewDesign(pid, {...draft, 'chat': old}, 'School', 0),
        throwsA(isA<Problem>()),
      );
      final plan = db.reviewDesign(pid, draft, 'School', 0);
      db.apply(plan, direct: true);
      expect(() => db.apply(plan, direct: true), throwsA(isA<Problem>()));
      for (var i = 0; i < 2; i++) {
        reopen();
        expect(query('SELECT * FROM School'), [
          [1, 'new'],
        ]);
        expect(query('SELECT * FROM Books'), isEmpty);
        expect(db.chatState(old), isEmpty);
        expect(query('SELECT count(*) FROM _orbit_receipts').single.single, 4);
      }
    },
  );
  test(
    'A06 mapped child delta survives parent commit restart Undo Redo Save and two restarts',
    () {
      apply("INSERT INTO School VALUES(1,'School')");
      final ref = link();
      final child = <String, dynamic>{
        'kind': 'insert',
        'table': 'Books',
        'id': uid(),
        'patch': {'school': '1'},
      };
      final original = stage([
        {'id': uid(), 'kind': 'rename', 'table': 'School', 'name': 'Classes'},
        ref,
        child,
      ]);
      final h = history([])
        ..change(snap([ref]))
        ..change(snap([ref, child]));
      final s = db.chatState(owner);
      s['sessions'][pid]['undo'] = {'Books': stacks(h)};
      db.state(pid, s);
      db.apply(db.reviewDesign(pid, original, 'School', 0), direct: true);
      reopen();
      final stack = db.chatState(owner)['sessions'][pid]['undo']['Books'];
      final now = history(List<Json>.from(restored()['ops']));
      expect(stack['snapshot'], digest(now.value));
      now.decodeHistory(stack);
      now.undo();
      expect(jsonDecode(now.value)['ops'].single['ref']['table'], 'Classes');
      now.redo();
      expect(now.value, snap(List<Json>.from(restored()['ops'])));
      db.apply(db.reviewDesign(pid, restored(), 'Books', 0), direct: true);
      for (var i = 0; i < 2; i++) {
        reopen();
        expect(query('PRAGMA foreign_key_list(Books)').single.sublist(2, 5), [
          'Classes',
          'school',
          'ID',
        ]);
        expect(query('SELECT * FROM Books'), [
          [1, 1],
        ]);
        expect(query('SELECT Name FROM Classes').single.single, 'School');
      }
    },
  );
}

String snap(List<Json> ops) => jsonEncode({'ops': ops, 'blank': null});
