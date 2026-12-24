import 'support/settle.dart';
import 'support/interface.dart';
import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit/engine/worker.dart';
import 'package:orbit/main.dart';
import 'package:orbit/features/designer/sheet_viewport.dart';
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
  test(
    'R1c rename rewrites a compatible pending link once and Save B installs the intended FK',
    () {
      final original = stage([
        {'id': uid(), 'kind': 'rename', 'table': 'School', 'name': 'Classes'},
        link(),
      ]);
      final receipt = db.apply(
        db.reviewDesign(pid, original, 'School', 0),
        direct: true,
      );
      final after = restored();
      expect(after['ops'].single['ref']['table'], 'Classes');
      db.settleDesign(receipt.id, pid, true);
      reopen();
      expect(restored(), after);
      db.apply(db.reviewDesign(pid, restored(), 'Books', 0), direct: true);
      reopen();
      expect(query('PRAGMA foreign_key_list(Books)').single.sublist(2, 5), [
        'Classes',
        'school',
        'ID',
      ]);
      expect(db.chatState(owner)['draft'], 'SELECT 901');
    },
  );
  test(
    'R1c drop refuses incompatible pending link and retains SQL, both operation tokens and undo',
    () {
      final original = stage([
        {'id': uid(), 'kind': 'drop', 'table': 'School'},
        link(),
      ]);
      final before = db.chatState(owner);
      expect(
        () => db.reviewDesign(pid, original, 'School', 0),
        throwsA(isA<Problem>()),
      );
      reopen();
      expect(db.chatState(owner), before);
      expect(query('SELECT * FROM School'), isEmpty);
      expect(query('PRAGMA foreign_key_list(Books)'), isEmpty);
    },
  );
  test(
    'R1b stale linked Run rejected, previously copied SQL remains immutable',
    () {
      final original = stage([
        {
          'id': uid(),
          'kind': 'insert',
          'table': 'School',
          'patch': {'Name': 'retained'},
        },
      ]);
      final review = db.reviewDesign(pid, original, 'School', 0);
      final text = review.plan.source;
      expect(text, contains('retained'));
      final state = db.chatState(owner);
      state.addAll({
        'draft': text,
        'draftTarget': pid,
        'delivery': digest(review.plan.design),
      });
      db.state(pid, state);
      db.checkDelivery(pid, review.plan);
      final captured = db.chatState(owner);
      db.chatId = uid();
      apply('DROP TABLE School');
      apply('CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT UNIQUE)');
      reopen();
      expect(() => db.apply(review), throwsA(isA<Problem>()));
      expect(db.chatState(owner), captured);
      expect(query('SELECT * FROM School'), isEmpty);
      expect(review.plan.source, text);
      expect(restored(), original);
    },
  );
  test(
    'EDIT failed second insert leaves all original rows, both drafts and undo intact',
    () {
      apply("INSERT INTO School VALUES(7,'duplicate')");
      final original = stage([
        for (final name in ['first', 'duplicate'])
          {
            'id': uid(),
            'kind': 'insert',
            'table': 'School',
            'patch': {'Name': name},
          },
      ]);
      final captured = db.chatState(owner);
      Object? rejected;
      try {
        final review = db.reviewDesign(pid, original, 'School', 0);
        db.apply(review, direct: true);
      } catch (e) {
        rejected = e;
      }
      expect(
        rejected.toString(),
        matches(
          RegExp('unique|duplicate|already|constraint', caseSensitive: false),
        ),
      );
      reopen();
      expect(query('SELECT * FROM School'), [
        [7, 'duplicate'],
      ]);
      expect(db.chatState(owner), captured);
    },
  );

  Future<void> open(WidgetTester t, LocalFlow flow) async {
    if (!t.testTextInput.isRegistered) {
      t.testTextInput.register();
      addTearDown(t.testTextInput.unregister);
    }
    await t.pumpWidget(Orbit(flow));
    await t.settleOrbit();
  }

  Future<void> mouse(WidgetTester t, Finder f) async {
    expect(f, findsWidgets);
    await t.ensureVisible(f.first);
    await t.settleOrbit();
    expect(f.hitTestable(), findsWidgets);
    await t.tap(f.hitTestable().first, kind: PointerDeviceKind.mouse);
    await t.settleOrbit();
  }

  testWidgets(
    'FORM POINTER 32-column limit and create exactly once without touch',
    (t) async {
      await open(t, LocalFlow(dir.path));
      await createFromActions(t);
      final fields = find.byType(TextField);
      await t.enterText(fields.first, 'Roster');
      for (int index = 0; index < 32; index++) {
        if (index != 0) await mouse(t, find.text('Add Column'));
        await t.enterText(fields.last, 'field$index');
        await t.settleOrbit();
      }
      expect(
        t
            .widget<Semantics>(find.byKey(const ValueKey('add-column-card')))
            .properties
            .enabled,
        isFalse,
      );
      expect(
        query("SELECT name FROM sqlite_master WHERE name='Roster'"),
        isEmpty,
      );
      await mouse(t, find.text('Create Table').last);
      expect(query("SELECT name FROM sqlite_master WHERE name='Roster'"), [
        ['Roster'],
      ]);
      expect(
        query('PRAGMA table_info(Roster)').map((r) => r[1]),
        List.generate(32, (n) => 'field$n'),
      );
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'EDIT POINTER hover, wheel and multi-row scoped Save by mouse plus keyboard',
    (t) async {
      apply(
        "CREATE TABLE People(ID INTEGER PRIMARY KEY,Name TEXT,English TEXT,Science TEXT,Geography TEXT,History TEXT,Physics TEXT,Maths TEXT)",
      );
      apply("INSERT INTO People(ID, Name) VALUES(1,'Ana')");
      apply("INSERT INTO People(ID, Name) VALUES(2,'Jay')");
      await open(t, LocalFlow(dir.path));
      await mouse(t, find.text('Design'));
      await mouse(t, find.text('People'));
      await mouse(t, find.byTooltip('Compare Rows'));
      final view = find.byType(SheetViewport);
      final grid = t.state<SheetViewportState>(view);
      expect(grid.horizontal.position.maxScrollExtent, greaterThan(0));
      final cursor = TestGesture(
        dispatcher: t.sendEventToBinding,
        device: 71,
        pointer: 71,
        kind: PointerDeviceKind.mouse,
      );
      await cursor.addPointer(location: t.getCenter(view));
      await cursor.moveTo(t.getCenter(find.text('Ana')));
      await t.settleOrbit();
      for (final dx in [130.0, -130.0]) {
        await t.sendEventToBinding(
          PointerScrollEvent(
            device: 71,
            position: t.getRect(view).topCenter + const Offset(0, 80),
            kind: PointerDeviceKind.mouse,
            scrollDelta: Offset(dx, 0),
          ),
        );
        await t.settleOrbit();
        if (dx > 0) expect(grid.horizontal.offset, greaterThan(0));
      }
      expect(grid.horizontal.offset, 0);
      await cursor.removePointer();
      await mouse(t, find.byTooltip('Back'));
      for (final pair in [('Ana', '001'), ('Jay', '002')]) {
        await mouse(t, find.text(pair.$1));
        await mouse(t, find.text(pair.$1).last);
        await t.enterText(valueInput, 'temporary');
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.settleOrbit();
        expect(find.text(pair.$1), findsNWidgets(2));
        await mouse(t, find.text(pair.$1).last);
        await t.enterText(valueInput, pair.$2);
        await keyboardStep(t);
      }
      expect(query('SELECT Name FROM People ORDER BY ID'), [
        ['Ana'],
        ['Jay'],
      ]);
      await mouse(t, find.byTooltip('Undo'));
      expect(
        find.descendant(of: find.byType(ListTile), matching: find.text('Jay')),
        findsOneWidget,
      );
      await mouse(t, find.byTooltip('Redo'));
      expect(
        find.descendant(of: find.byType(ListTile), matching: find.text('002')),
        findsOneWidget,
      );
      await mouse(t, find.text('Save'));
      await t.pumpWidget(const SizedBox());
      reopen();
      expect(query('SELECT Name FROM People ORDER BY ID'), [
        ['001'],
        ['002'],
      ]);
    },
  );
  testWidgets('SQL Stop does not publish or replay the interrupted statement', (
    t,
  ) async {
    final flow = LocalFlow(dir.path)..pending = Completer<void>();
    await open(t, flow);
    final input = find.byType(TextField);
    const text = 'SELECT 442 AS score';
    await t.enterText(input, text);
    await mouse(t, find.byTooltip('Run'));
    expect(t.widget<TextField>(input).readOnly, isTrue);
    await mouse(t, find.byTooltip('Stop'));
    expect(flow.stops, 1);
    expect(flow.calls, 1);
    expect(t.widget<TextField>(input).controller!.text, text);
    expect(t.widget<TextField>(input).readOnly, isFalse);
    expect(find.text('442'), findsNothing);
    await mouse(t, find.byTooltip('Run'));
    expect(flow.calls, 2);
    expect(find.text('442'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}

class LocalFlow extends Repository {
  LocalFlow(super.root);
  int calls = 0, stops = 0;
  Completer<void>? pending;
  @override
  Future<dynamic> call(String op, String pid, [Json data = const {}]) async {
    if (op == 'submit') {
      calls++;
      if (pending != null) {
        await pending!.future;
        pending = null;
        throw const Problem('Stopped. Try a smaller query.', 9);
      }
    }
    return Job(root, op, pid, data, 0).run();
  }

  @override
  void stop() {
    if (pending != null && !pending!.isCompleted) {
      stops++;
      pending!.complete();
    }
  }
}
