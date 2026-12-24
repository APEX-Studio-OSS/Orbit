import 'support/settle.dart';
import 'package:orbit/features/designer/sheet_viewport.dart';
import 'support/interface.dart';
import 'package:orbit/data/catalog.dart';
import 'dart:convert';
import 'package:orbit/features/designer/design.dart';
import 'package:orbit/engine/execution.dart' show digest;
import 'support/clipboard_check.dart';
import 'package:orbit/app/workspace.dart';
import 'package:orbit/ui/controls.dart';
import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit/engine/worker.dart';
import 'package:orbit/main.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';

void main() {
  late Store db;
  late Directory dir;
  late String pid, owner;
  void apply(String sql) => db.apply(db.submit(pid, Statement(sql)) as Review);
  List query(String sql) => db.withDb(
    pid,
    (d) => d.select(sql).map((r) => r.values.toList()).toList(),
  );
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
    await Scrollable.ensureVisible(t.element(f.first), alignment: .5);
    await t.settleOrbit();
    expect(f.hitTestable(), findsWidgets);
    await t.tap(f.hitTestable().first, kind: PointerDeviceKind.mouse);
    await t.settleOrbit();
  }

  Future<void> press(WidgetTester t, String label) =>
      mouse(t, find.text(label));
  Future<void> tap(WidgetTester t, String label) =>
      mouse(t, find.byTooltip(label));
  Future<void> grid(WidgetTester t, LocalFlow flow, String name) async {
    await open(t, flow);
    await press(t, 'Design');
    await press(t, name);
  }

  final input = find.byType(TextField);
  String value(WidgetTester t) => t.widget<TextField>(input).controller!.text;
  Future<void> close(WidgetTester t) async {
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  }

  Future<void> chord(WidgetTester t, LogicalKeyboardKey key) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(key);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.settleOrbit();
  }

  String clipboard = '';
  late ClipboardCheck mirror;
  void capture(WidgetTester t) {
    mirror = ClipboardCheck(t);
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') {
        clipboard = c.arguments['text'];
        mirror.forward(c);
        return null;
      }
      if (c.method == 'Clipboard.getData') {
        return {'text': clipboard};
      }
      if (c.method == 'Clipboard.hasStrings') {
        return {'value': clipboard.isNotEmpty};
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  }

  testWidgets(
    'A10 locked row label discloses no serialized data. Only an individual cell is copyable',
    (t) async {
      capture(t);
      db.withDb(pid, (d) {
        d.execute('CREATE TABLE Notes(Token TEXT,Detail TEXT)');
        d.execute('INSERT INTO Notes VALUES(?,?)', ['001', 'second field']);
      });
      await grid(t, LocalFlow(dir.path), 'Notes');
      await mouse(t, find.bySemanticsLabel(RegExp(r'Row 1\b')).first);
      expect(find.textContaining('unique key'), findsWidgets);
      expect(find.textContaining('{"Token":'), findsNothing);
      expect(find.text('Copy'), findsNothing);
      expect(mirror.writes, 0);
      await t.pump(const Duration(seconds: 6));
      await t.settleOrbit();
      await mouse(t, find.text('001').last);
      await press(t, 'Copy Value');
      expect(clipboard, '001');
      await mirror.verify('001', 1);
      expect(find.textContaining('{"Token":'), findsNothing);
      await close(t);
    },
  );

  testWidgets(
    'A10 orphan fields, stored statement and held recovery copy only the explicit target',
    (t) async {
      capture(t);
      const field = '  001\nবাংলা';
      final removed = uid();
      db.prefer(
        'kept:$removed:${uid()}',
        jsonEncode({
          'sessions': {
            removed: {
              'detached': [
                {
                  'editing': {
                    'text': field,
                    'old': 'hidden-old',
                    'rid': 'hidden-id',
                  },
                },
              ],
            },
          },
        }),
      );
      final copies = db.orphanCopies();
      expect(copies.single['fields'], [
        {'label': 'Value', 'value': field},
      ]);
      db.state(pid, {
        'draft': 'SELECT 021',
        'held': ['SELECT 022', 'SELECT 023'],
      });
      final title =
          db.recent().firstWhere((entry) => entry['id'] == owner)['title']
              as String;
      await open(t, LocalFlow(dir.path));
      await tap(t, 'Menu');
      await press(t, 'Databases');
      await press(t, 'Recover unavailable database copies');
      // The recovery sheet can only open after the previous route completes.
      for (
        var i = 0;
        i < 60 && find.text('Copy Value').evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.settleOrbit();
      expect(find.text('Copy Value'), findsOneWidget);
      expect(find.textContaining('hidden-old'), findsNothing);
      expect(find.textContaining('hidden-id'), findsNothing);
      await press(t, 'Copy Value');
      expect(clipboard, field);
      await mirror.verify(field, 1);
      await press(t, 'Remove These Copies');
      await press(t, 'Cancel');
      await mirror.verify(field, 1);
      expect(db.orphanCopies().single['pid'], removed);
      await tap(t, 'Menu');
      await press(t, title);
      await tap(t, 'Unsaved Statements');
      await mouse(t, find.text('Copy SQL').last);
      expect(clipboard, 'SELECT 023');
      await mirror.verify('SELECT 023', 2);
      await close(t);
    },
  );

  testWidgets(
    'R3 A11Y unsupported and unresolved cells are announced, inspect keeps editing and Next skips both',
    (t) async {
      db.withDb(pid, (d) {
        d.execute(
          "CREATE TABLE Friends(Name TEXT,bin BLOB GENERATED ALWAYS AS (NULL) VIRTUAL,bad TEXT REFERENCES School(ID),Grade TEXT,ID INTEGER PRIMARY KEY)",
        );
        d.execute("INSERT INTO Friends(Name,Grade) VALUES('Ada','A')");
      });
      await grid(t, LocalFlow(dir.path), 'Friends');
      await press(t, 'Ada');
      await mouse(t, find.text('Ada').last);
      await t.enterText(valueInput, 'temporary');
      await t.settleOrbit();
      for (final e in [
        ('bin', 'SQLite calculates this value'),
        ('bad', 'link needs one matching unique key'),
      ]) {
        final f = find.bySemanticsLabel(RegExp('${e.$1}, row 1'));
        final node = t.getSemantics(f).getSemanticsData();
        expect(node.hint, contains(e.$2));
        expect(node.hint, contains('Inspect value'));
        await t.ensureVisible(f);
        await t.settleOrbit();
        await t.tap(f);
        await t.settleOrbit();
        expect(find.textContaining(e.$2), findsWidgets);
        expect(t.widget<TextField>(valueInput).controller!.text, 'temporary');
        if (find.text('Cell Value').evaluate().isNotEmpty) {
          await press(t, 'Close');
        }
        expect(t.widget<TextField>(valueInput).focusNode!.hasFocus, isTrue);
        await t.pump(const Duration(seconds: 6));
        await t.settleOrbit();
      }
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.settleOrbit();
      expect(t.widget<TextField>(valueInput).controller!.text, 'A');
      expect(query('SELECT Name,bin,bad,Grade FROM Friends'), [
        ['Ada', null, null, 'A'],
      ]);
      await close(t);
    },
  );
  testWidgets('FORM reserved or duplicate rename is rejected before staging', (
    t,
  ) async {
    await grid(t, LocalFlow(dir.path), 'School');
    await press(t, 'School');
    expect(find.text('Edit Table'), findsOneWidget);
    for (final p in [
      ('sqlite_student', 'Start a name with a letter'),
      ('bOoks', 'already exists'),
    ]) {
      await t.enterText(input, p.$1);
      await t.settleOrbit();
      expect(find.textContaining(p.$2), findsOneWidget);
      await press(t, 'Save');
      expect(query("SELECT name FROM sqlite_schema WHERE name='School'"), [
        ['School'],
      ]);
      await t.settleOrbit();
      expect(find.text('Edit Table'), findsOneWidget);
    }
    await tap(t, 'Back');
    expect(
      query(
        "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('School','Books') ORDER BY name",
      ),
      [
        ['Books'],
        ['School'],
      ],
    );
    await close(t);
  });
  testWidgets(
    'R1b no Design export, old immutable linked SQL still loads and stale Run refuses identical replacement',
    (t) async {
      capture(t);
      final flow = LocalFlow(dir.path);
      await grid(t, flow, 'School');
      await press(t, 'Add Row');
      await t.enterText(valueInput, '308');
      await keyboardStep(t);
      expect(find.text('SQL'), findsNothing);
      expect(find.text('Open in SQL'), findsNothing);
      expect(find.text('Copy SQL'), findsNothing);
      expect(mirror.writes, 0);
      final design = t.state<DesignerState>(find.byType(Designer));
      final id = design.widget.chat;
      expect(await design.widget.flush(), isTrue);
      await close(t);
      db.chatId = id;
      final prior = db.chatState(id);
      final plan = db
          .reviewDesign(pid, prior['canvases'][pid], 'School', 0)
          .plan;
      final exported = plan.source;
      expect(exported.toUpperCase(), contains('INSERT'));
      expect(exported, contains('308'));
      // Seed the supported old linked composer state without a new export path.
      db.state(pid, {
        ...prior,
        'design': false,
        'draft': exported,
        'draftTarget': pid,
        'deliveryScope': 'School',
        'delivery': digest(plan.design),
      });
      await open(t, flow);
      await tap(t, 'Menu');
      await press(t, db.recent().firstWhere((r) => r['id'] == id)['title']);
      await press(t, 'SQL Draft');
      expect(value(t), exported);
      expect(query('SELECT * FROM School'), isEmpty);
      expect(flow.calls, 0);
      db.chatId = uid();
      apply('DROP TABLE School');
      apply('CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT UNIQUE)');
      await tap(t, 'Run');
      expect(query('SELECT * FROM School'), isEmpty);
      expect(mirror.writes, 0);
      expect(value(t), exported);
      expect(
        find.textContaining(
          RegExp('changed|different|older|refresh|stale', caseSensitive: false),
        ),
        findsWidgets,
      );
      await close(t);
    },
  );
  testWidgets(
    'INPUT SQL Ctrl Enter respects composition, clipboard, stored snapshot and dismissal',
    (t) async {
      capture(t);
      final flow = LocalFlow(dir.path);
      for (int i = 1; i <= 9; i++) {
        apply("INSERT INTO School VALUES($i,'Student$i')");
      }
      await open(t, flow);
      const sql = 'SELECT Name FROM School ORDER BY ID';
      await t.showKeyboard(input);
      t.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: sql,
          selection: TextSelection.collapsed(offset: 6),
          composing: TextRange(start: 0, end: 6),
        ),
      );
      await t.settleOrbit();
      await chord(t, LogicalKeyboardKey.enter);
      expect(flow.calls, 0);
      await t.enterText(input, sql);
      await chord(t, LogicalKeyboardKey.keyA);
      await chord(t, LogicalKeyboardKey.keyC);
      expect(clipboard, sql);
      await mirror.verify(sql, 1);
      await t.enterText(input, '');
      await chord(t, LogicalKeyboardKey.keyV);
      expect(value(t), sql);
      await chord(t, LogicalKeyboardKey.enter);
      expect(flow.calls, 1);
      await mouse(t, find.byTooltip('Copy SQL').first);
      expect(clipboard, sql);
      await mirror.verify(sql, 2);
      db.chatId = uid();
      apply("UPDATE School SET Name='Changed' WHERE ID=9");
      await Scrollable.ensureVisible(
        t.element(find.text('Expand all 9 rows')),
        alignment: .5,
      );
      await t.settleOrbit();
      await press(t, 'Expand all 9 rows');
      expect(find.textContaining('Snapshot'), findsWidgets);
      final grid = t.state<SheetViewportState>(find.byType(SheetViewport));
      final title = find.descendant(
        of: find.byType(SheetViewport),
        matching: find.text('Name'),
      );
      final heading = t.getRect(title);
      grid.vertical.jumpTo(grid.vertical.position.maxScrollExtent);
      await t.settleOrbit();
      expect(t.getRect(title), heading);
      expect(find.text('Student9'), findsOneWidget);
      expect(find.text('Changed'), findsNothing);
      await press(t, 'Copy Result');
      expect(clipboard, contains('Student9'));
      expect(clipboard, isNot(contains('Changed')));
      expect(
        clipboard,
        Grid(['Name'], List.generate(9, (i) => ['Student${i + 1}'])).text,
      );
      await mirror.verify(clipboard, 3);
      await t.binding.handlePopRoute();
      await t.settleOrbit();
      expect(find.textContaining('Snapshot'), findsNothing);
      expect(flow.calls, 1);
      await close(t);
    },
  );
  testWidgets(
    'A17 photo result received while inactive waits for actual resume after cancel',
    (t) async {
      final messenger = t.binding.defaultBinaryMessenger;
      var attempts = 0;
      messenger.setMockMethodCallHandler(documents, (call) async {
        if (call.method != 'photo' || ++attempts == 1) return null;
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        return base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        );
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(documents, null);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      });
      await open(t, LocalFlow(dir.path));
      await tap(t, 'Menu');
      await press(t, 'Settings');
      await mouse(t, find.bySemanticsLabel('Change Photo'));
      await press(t, 'Choose Photo');
      // The pending picker animates. Leave simulated time inside the deadline.
      await mouse(t, find.bySemanticsLabel('Change Photo'));
      await t.tap(find.text('Choose Photo'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 310));
      await t.pump();
      await t.pump();
      expect(attempts, 2);
      await t.pump();
      expect(find.text('Crop Photo'), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      for (
        int i = 0;
        i < 30 && find.text('Crop Photo').evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.settleOrbit();
      expect(find.text('Crop Photo'), findsOneWidget);
      await close(t);
    },
  );
  testWidgets(
    'SETTINGS NATIVE platform cancellation and permission failure sanitized with retry',
    (t) async {
      var attempts = 0;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(documents, (c) async {
        if (c.method == 'photo' && ++attempts == 2) {
          throw PlatformException(code: 'denied', message: 'private_path');
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(documents, null));
      await open(t, LocalFlow(dir.path));
      await tap(t, 'Menu');
      await press(t, 'Settings');
      await mouse(t, find.bySemanticsLabel('Change Photo'));
      await press(t, 'Choose Photo');
      expect(attempts, 1);
      await mouse(t, find.bySemanticsLabel('Change Photo'));
      await press(t, 'Choose Photo');
      expect(attempts, 2);
      expect(find.textContaining('private_path'), findsNothing);
      expect(find.textContaining('Choose a local photo'), findsOneWidget);
      await mouse(t, find.bySemanticsLabel('Change Photo'));
      await press(t, 'Choose Photo');
      expect(attempts, 3);
      await close(t);
    },
  );
  testWidgets(
    'DB2 quick double selection and A B A keeps each SQL draft on its original ID',
    (t) async {
      final other = db.create('Ground', select: false);
      final flow = LocalFlow(dir.path);
      await open(t, flow);
      for (final step in [
        ('Arrow', 'Ground', 'SELECT 781'),
        ('Ground', 'Arrow', 'SELECT 234'),
      ]) {
        await t.enterText(input, step.$3);
        expect(databaseLabel(step.$1), findsWidgets);
        await openDatabases(t);
        final pt = t.getCenter(find.text(step.$2).hitTestable().last);
        await t.tapAt(pt);
        await t.tapAt(pt);
        await t.settleOrbit();
        await expectDatabase(t, step.$2);
      }
      expect(value(t), 'SELECT 781');
      expect(flow.calls, 0);
      await openDatabases(t);
      await press(t, 'Ground');
      await expectDatabase(t, 'Ground');
      expect(value(t), 'SELECT 234');
      expect(other, isNot(pid));
      expect(flow.calls, 0);
      await close(t);
    },
  );
  for (final b in Brightness.values) {
    testWidgets(
      'A11Y nonlinear bold RTL focus order, labelled actions and reduced motion $b',
      (t) async {
        final flow = LocalFlow(dir.path);
        await t.pumpWidget(
          MaterialApp(
            theme: theme(b),
            home: Builder(
              builder: (c) => MediaQuery(
                data: MediaQuery.of(c).copyWith(
                  textScaler: const Scale(),
                  highContrast: true,
                  boldText: true,
                  disableAnimations: true,
                ),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Workspace(flow),
                ),
              ),
            ),
          ),
        );
        await t.settleOrbit();
        expect(
          t.getSemantics(find.byTooltip('Menu')).getSemanticsData().tooltip,
          'Menu',
        );
        expect(
          t
              .getSemantics(find.byKey(const ValueKey('primary-Run')))
              .getSemanticsData()
              .label,
          'Run',
        );
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        final nodes = <FocusNode>[];
        for (var i = 0; i < 16; i++) {
          await t.sendKeyEvent(LogicalKeyboardKey.tab);
          await t.settleOrbit();
          final node = FocusManager.instance.primaryFocus!;
          if (nodes.contains(node)) {
            break;
          }
          nodes.add(node);
        }
        expect(nodes.length, greaterThanOrEqualTo(4));
        expect(flow.calls, 0);
        await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await t.settleOrbit();
        expect(FocusManager.instance.primaryFocus, nodes.last);
        await close(t);
      },
    );
    testWidgets(
      'R5c SQL snapshot extreme ID header and hit alignment sparse 32 columns $b',
      (t) async {
        final dir = b == Brightness.light
            ? TextDirection.ltr
            : TextDirection.rtl;
        for (final n in [1, 32, 1]) {
          List? hit;
          final data = Grid(
            [for (int i = 0; i < n; i++) 'header$i'],
            [
              [999999999, for (int i = 1; i < n; i++) i == 31 ? 'tail' : null],
            ],
          );
          await t.pumpWidget(
            MaterialApp(
              theme: theme(b),
              home: Scaffold(
                body: Directionality(
                  textDirection: dir,
                  child: SizedBox(
                    width: 320,
                    child: Results(data, edit: (row) => hit = row),
                  ),
                ),
              ),
            ),
          );
          await t.settleOrbit();
          for (final i in n == 1 ? [0] : [0, 31]) {
            final item = find.text(i == 0 ? '999999999' : 'tail');
            await t.ensureVisible(item);
            await t.settleOrbit();
            final head = t.getRect(find.text('header$i'));
            final cell = t.getRect(item);
            expect(head.left, closeTo(cell.left, 0.01));
            expect(head.right, closeTo(cell.right, 0.01));
            expect(cell.top, greaterThan(head.bottom));
            expect(item.hitTestable(), findsOneWidget);
            hit = null;
            await t.tap(item);
            await t.settleOrbit();
            expect(hit, data.rows.first);
          }
        }
        await close(t);
      },
    );
  }
}

class Scale extends TextScaler {
  const Scale();
  @override
  double get textScaleFactor => 1.7;
  @override
  double scale(double f) => f * (f < 16 ? 1.85 : 1.40);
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
