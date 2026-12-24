import 'dart:ui' as ui;
import 'support/settle.dart';
import 'support/interface.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/main.dart';
import 'recovery_widgets_test.dart' show ControlledRepository;

void main() {
  late Directory root;
  late Store store;
  late String pid;
  late ControlledRepository repo;
  setUp(() {
    root = Directory.systemTemp.createTempSync('orbit-ui-');
    repo = ControlledRepository(root.path);
    store = Store(root.path);
    pid = store.create('Lab');
  });
  tearDown(() {
    store.close();
    root.deleteSync(recursive: true);
  });
  void apply(String sql) =>
      store.apply(store.submit(pid, Statement(sql)) as Review);
  Future<void> mount(WidgetTester t) async {
    final dpr = t.binding is LiveTestWidgetsFlutterBinding
        ? t.view.devicePixelRatio
        : 1.0;
    t.view.devicePixelRatio = dpr;
    t.view.physicalSize = const Size(393, 850) * dpr;
    addTearDown(t.view.reset);
    await t.pumpWidget(Orbit(repo));
    await t.settleOrbit();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f.last);
    await t.settleOrbit();
    await t.tap(f.last);
    await t.settleOrbit();
  }

  Future<void> button(WidgetTester t, String label) => tap(t, find.text(label));
  Future<void> openTable(WidgetTester t, String name) async {
    if (find.text('Design').hitTestable().evaluate().isNotEmpty) {
      await button(t, 'Design');
    }
    for (
      var i = 0;
      i < 32 && find.text(name).hitTestable().evaluate().isEmpty;
      i++
    ) {
      await tap(t, find.byTooltip('Focus next table'));
    }
    await tap(t, find.text(name).hitTestable());
  }

  for (final decl in ['CHAR(50)', 'TEXT', '']) {
    testWidgets(
      'R27 R28 R45 R47 ${decl.isEmpty ? "untyped" : decl} column affinity, DECIMAL, literal NULL and SQL readback',
      (t) async {
        apply(
          'CREATE TABLE School(ID INTEGER PRIMARY KEY,Name $decl,Grade DECIMAL(12,3),Memo,Extra TEXT)',
        );
        apply("INSERT INTO School VALUES(1,'Ajay',1024.875,'NULL',NULL)");
        final schema = store.withDb(
          pid,
          (d) => d
              .select("SELECT sql FROM sqlite_schema WHERE name='School'")
              .single['sql'],
        );
        void verify(String name) {
          store.withDb(pid, (d) {
            expect(
              d
                  .select(
                    "SELECT name,typeof(name),Grade,typeof(Grade),Memo,typeof(Memo),Extra FROM School",
                  )
                  .single
                  .values
                  .toList(),
              [name, 'text', 1024.875, 'real', 'NULL', 'text', null],
            );
            expect(
              d
                  .select("SELECT sql FROM sqlite_schema WHERE name='School'")
                  .single['sql'],
              schema,
            );
            expect(
              d.select("PRAGMA integrity_check").single.values.single,
              'ok',
            );
          });
        }

        await mount(t);
        await openTable(t, 'School');
        await button(t, 'Ajay');
        await button(t, 'Ajay');
        await t.enterText(valueInput, 'মীরা 007');
        await keyboardStep(t);
        verify('Ajay');
        await button(t, 'Save');
        verify('মীরা 007');
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'R30 R17 R18 R32 R53 focused blanks removed, trash staged, undo, cancel and explicit commit',
    (t) async {
      apply('CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT)');
      apply("INSERT INTO School VALUES(1,'Ajay')");
      void exists(bool value) => store.withDb(pid, (d) {
        expect(
          d.select("SELECT name FROM sqlite_schema WHERE name='School'"),
          hasLength(value ? 1 : 0),
        );
      });
      await mount(t);
      await openTable(t, 'School');
      await tap(t, find.byKey(const ValueKey('add-row-card')));
      expect(find.text('1 saved · 1 new'), findsOneWidget);
      await button(t, 'Delete Row');
      expect(find.text('1 saved'), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('add-row-card')));
      await t.enterText(valueInput, 'Unfinished');
      await t.settleOrbit();
      await button(t, 'Delete Row');
      expect(find.text('1 saved'), findsOneWidget);
      expect(find.text('Unfinished'), findsNothing);
      expect(find.text('Row 2'), findsNothing);
      await tap(t, find.textContaining('Columns ·'));
      await tap(t, find.byKey(const ValueKey('add-column-card')));
      expect(find.text('Columns · 3'), findsOneWidget);
      await button(t, 'Delete Column');
      expect(find.text('Columns · 2'), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('add-column-card')));
      await t.enterText(find.byType(TextField).last, 'Tentative');
      await t.settleOrbit();
      await button(t, 'Delete Column');
      expect(find.text('Columns · 2'), findsOneWidget);
      expect(find.text('Tentative'), findsNothing);
      expect(find.byTooltip('Delete Table'), findsOneWidget);
      await tap(t, find.byTooltip('Delete Table'));
      exists(true);
      expect(find.text('Deletion Pending'), findsOneWidget);
      await tap(t, find.byTooltip('Undo'));
      expect(find.text('Deletion Pending'), findsNothing);
      exists(true);
      await tap(t, find.byTooltip('Redo'));
      exists(true);
      await button(t, 'Save');
      exists(true);
      expect(find.text('Delete Table'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      await button(t, 'Cancel');
      expect(find.text('Deletion Pending'), findsOneWidget);
      exists(true);
      await button(t, 'Save');
      await button(t, 'Delete Table');
      exists(false);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'R29 R31 required conflict, Roll duplicate, local validation, rollback',
    (t) async {
      apply(
        'CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT,Roll INTEGER UNIQUE)',
      );
      apply("INSERT INTO School VALUES(1,'Amina',41)");
      apply("INSERT INTO School VALUES(2,NULL,52)");
      await mount(t);
      await openTable(t, 'School');
      await tap(t, find.textContaining('Columns ·'));
      await tap(t, find.byTooltip('Options For Name'));
      await button(t, 'Required');
      await button(t, 'Save');
      final issue = find.text(
        'Name has a missing value. Fill each row before requiring this column.',
      );
      expect(issue, findsOneWidget);
      expect(
        (t.getCenter(issue).dy - t.getCenter(find.text('Required')).dy).abs(),
        lessThan(125),
      );
      await button(t, 'Required');
      expect(issue, findsNothing);
      await tap(t, find.byTooltip('Collapse Name'));
      await tap(t, find.textContaining('Rows ·'));
      await button(t, 'Amina');
      await button(t, '41');
      await t.enterText(valueInput, '52');
      await keyboardStep(t);
      await button(t, 'Save');
      expect(find.text('Roll 52 is already in use.'), findsOneWidget);
      expect(
        store.withDb(
          pid,
          (d) => d
              .select('SELECT Roll FROM School ORDER BY ID')
              .map((r) => r['Roll'])
              .toList(),
        ),
        [41, 52],
      );
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('R31 missing manual key and correcting ID preserves 007', (
    t,
  ) async {
    apply('CREATE TABLE School(ID TEXT PRIMARY KEY,Name TEXT)');
    await mount(t);
    await openTable(t, 'School');
    await tap(t, find.byKey(const ValueKey('add-row-card')));
    await button(t, 'Save');
    expect(find.textContaining('ID is required'), findsOneWidget);
    expect(store.withDb(pid, (d) => d.select('SELECT * FROM School')), isEmpty);
    await t.enterText(valueInput, '007');
    await keyboardStep(t);
    await button(t, 'Save');
    expect(
      store.withDb(pid, (d) => d.select('SELECT ID FROM School').single['ID']),
      '007',
    );
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'R58 line sheet inline link removal, explicit Save and row preservation',
    (t) async {
      apply('CREATE TABLE School(ID INTEGER PRIMARY KEY)');
      apply(
        'CREATE TABLE Teachers(ID INTEGER PRIMARY KEY,SchoolID INTEGER REFERENCES School(ID))',
      );
      apply('INSERT INTO School VALUES(1)');
      apply('INSERT INTO Teachers VALUES(7,1)');
      const fk = 'PRAGMA foreign_key_list(Teachers)';
      void linked(bool yes) => expect(
        store.withDb(pid, (d) => d.select(fk)),
        hasLength(yes ? 1 : 0),
      );
      await mount(t);
      await button(t, 'Design');
      linked(true);
      final label = find.byTooltip('Teachers.SchoolID references School.ID');
      expect(label, findsOneWidget);
      final target = find.descendant(of: label, matching: find.byType(InkWell));
      expect(target, findsOneWidget);
      final node = t.getSemantics(target);
      expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
      expect(node.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
      expect(
        node.getSemanticsData().tooltip,
        'Teachers.SchoolID references School.ID',
      );
      node.owner!.performAction(node.id, ui.SemanticsAction.tap);
      await t.settleOrbit();
      expect(find.text('Open School'), findsOneWidget);
      expect(find.text('Edit Link'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Teachers.SchoolID references School.ID'),
        findsOneWidget,
      );
      await button(t, 'Edit Link');
      expect(find.text('Relationship'), findsNothing);
      expect(find.text('Link To Another Table'), findsOneWidget);
      expect(find.byTooltip('View Connection'), findsOneWidget);
      await button(t, 'Remove Link');
      linked(true);
      await button(t, 'Save');
      linked(false);
      expect(
        store.withDb(
          pid,
          (d) => d.select('SELECT * FROM Teachers').single.values.toList(),
        ),
        [7, 1],
      );
      await t.pumpWidget(const SizedBox());
    },
  );
}
