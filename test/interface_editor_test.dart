import 'support/settle.dart';
import 'package:orbit/data/catalog.dart';
import 'support/interface.dart';
import 'package:orbit/features/designer/design.dart';
import 'package:orbit/features/designer/sheet_viewport.dart';
import 'dart:io';
import 'package:flutter/scheduler.dart' show timeDilation;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/main.dart';
import 'package:orbit/ui/controls.dart' show OrbitMark;
import 'recovery_widgets_test.dart' show ControlledRepository;

void main() {
  late Directory root;
  late ControlledRepository repo;
  late Store db;
  late String pid;
  void write(String sql) => db.apply(db.submit(pid, Statement(sql)) as Review);
  setUp(() {
    root = Directory.systemTemp.createTempSync('orbit-ui-');
    db = Store(root.path);
    pid = db.create('Ground');
    repo = ControlledRepository(root.path);
  });
  tearDown(() {
    db.close();
    root.deleteSync(recursive: true);
  });
  Future<void> press(WidgetTester t, Finder f) async {
    expect(f, findsWidgets);
    await t.ensureVisible(f.first);
    await t.settleOrbit();
    await t.tap(f.hitTestable().first);
    await t.settleOrbit();
  }

  Future<void> tap(WidgetTester t, String text) => press(t, find.text(text));
  Future<void> mount(WidgetTester t) async {
    if (!t.testTextInput.isRegistered) {
      t.testTextInput.register();
      addTearDown(t.testTextInput.unregister);
    }
    await t.pumpWidget(Orbit(repo));
    await t.settleOrbit();
  }

  testWidgets('R13 in-list Add Row and keyboard without duplicate commands', (
    t,
  ) async {
    write('CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT,Roll INTEGER)');
    write("INSERT INTO School VALUES(1,'Mira Sen',22)");
    await mount(t);
    await tap(t, 'Design');
    await tap(t, 'School');
    final add = find.byKey(const ValueKey('add-row-card'));
    expect(add, findsOneWidget);
    expect(find.text('SQL'), findsNothing);
    final row = find.descendant(
      of: find.byType(ListTile),
      matching: find.text('Mira Sen'),
    );
    final origin = t.getTopLeft(row);
    final before = t.getRect(add);
    expect(before.width, greaterThan(300));
    // Live binding uses wall time. A debug build can take longer than the
    // entire transition to render one frame. Stretch only this geometry probe.
    final savedDilation = timeDilation;
    final live = t.binding is LiveTestWidgetsFlutterBinding;
    try {
      if (live) timeDilation = 8;
      await t.tap(row);
      await t.pump();
      await t.pump(Duration(milliseconds: live ? 240 : 60));
      await t.pump(Duration(milliseconds: live ? 240 : 60));
      final middle = t.getRect(add);
      await t.settleOrbit();
      expect(t.getTopLeft(row), origin);
      expect(middle.top, greaterThan(before.top));
      expect(middle.top, lessThan(t.getRect(add).top));
    } finally {
      timeDilation = savedDilation;
    }
    await t.ensureVisible(add);
    await t.settleOrbit();
    for (final sign in [-1, 1]) {
      final rect = t.getRect(add);
      await t.tapAt(rect.center + Offset(sign * (rect.width / 2 - 18), 0));
    }
    await t.settleOrbit();
    expect(find.text('1 saved · 1 new'), findsOneWidget);
    expect(find.byTooltip('Cancel cell edit'), findsNothing);
    expect(find.text('Next'), findsNothing);
    expect(find.text('Done'), findsNothing);
    expect(find.text('Add Row'), findsOneWidget);
    expect(valueInput.hitTestable(), findsOneWidget);
    expect(db.withDb(pid, (db) => db.select('SELECT * FROM School').length), 1);
    await t.pumpWidget(const SizedBox());
  });
  for (final size in [
    const Size(390, 810),
    const Size(320, 670),
    const Size(740, 360),
  ]) {
    testWidgets('Ground Application link $size', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      write('CREATE TABLE Grades(Score REAL PRIMARY KEY, Label TEXT)');
      write(
        'CREATE TABLE Application(ID INTEGER PRIMARY KEY,Name TEXT,Grade REAL)',
      );
      await mount(t);
      await tap(t, 'Design');
      await tap(t, 'Application');
      await tap(t, 'Columns · 3');
      await press(t, find.byTooltip('Options For Grade'));
      await tap(t, 'Link To Another Table');
      await chooseLink(t, 'Grades', 'Score');
      debugPrint('B16 $size route=Link key=Grades.Score');
      await tap(t, 'Save');
      expect(
        db
            .home(select: pid)['tables']
            .where((Relation v) => v.name == 'Application')
            .single
            .getField('Grade')
            .parent,
        'Grades',
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }

  Future<void> tip(WidgetTester t, String label) =>
      press(t, find.byTooltip(label));
  Future<void> openTable(WidgetTester t, String name) async {
    await mount(t);
    await tap(t, 'Design');
    await tap(t, name);
    expect(find.byTooltip('Switch database · Ground'), findsNothing);
    expect(find.byTooltip('Move column 1'), findsNothing);
  }

  Future<void> type(WidgetTester t, Finder field, String text) async {
    await t.enterText(field, text);
    await t.settleOrbit();
  }

  DesignerState designer(WidgetTester t) =>
      t.state<DesignerState>(find.byType(Designer));
  List<Object?> data(String sql) =>
      db.withDb(pid, (d) => d.select(sql).map((r) => r.values.single).toList());
  testWidgets(
    'B07 U01 blank starter inserts only, stale starter and duplicate submissions cannot run',
    (t) async {
      await mount(t);
      expect(find.text('Your offline SQL workspace'), findsNothing);
      expect(find.text('Create Your First Table'), findsNothing);
      expect(find.byTooltip('SQL help'), findsNothing);
      expect(find.byTooltip('Create Table'), findsNothing);
      expect(find.byType(OrbitMark), findsOneWidget);
      final input = find.byType(TextField);
      await type(t, input, 'SELECT Name FROM Application;');
      expect(find.text('Try SELECT 2 + 3'), findsNothing);
      await t.pump(const Duration(milliseconds: 260));
      await t.settleOrbit();
      expect(
        t.widget<TextField>(input).controller!.text,
        'SELECT Name FROM Application;',
      );
      expect(repo.submits, 0);
      await type(t, input, '');
      await type(t, input, 'SELECT 2 + 3;');
      expect(t.widget<TextField>(input).controller!.text, 'SELECT 2 + 3;');
      expect(repo.submits, 0);
      final run = find.byTooltip('Run');
      await t.tap(run);
      await t.tap(run);
      await t.settleOrbit();
      expect(find.text('5'), findsOneWidget);
      expect(repo.submits, 1);
      expect(find.byTooltip('Edit query'), findsNothing);
      expect(find.byTooltip('Copy SQL'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'B10 U02 creates and selects Class XII while preserving Ground SQL target',
    (t) async {
      await mount(t);
      const sql = 'SELECT 1842;';
      await type(t, find.byType(TextField), sql);
      await openDatabases(t);
      await press(t, find.bySemanticsLabel('Create Database'));
      await type(t, find.byType(TextField).last, 'Class XII');
      await tap(t, 'Create Database');
      await expectDatabase(t, 'Class XII');
      expect(db.preference('active'), isNot(pid));
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      await openDatabases(t);
      expect(
        t
            .widgetList<Semantics>(find.byType(Semantics))
            .where((s) => s.properties.selected == true),
        hasLength(1),
      );
      await tap(t, 'Ground');
      await expectDatabase(t, 'Ground');
      expect(db.preference('active'), pid);
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, sql);
      expect(repo.submits, 0);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'B11 U04 U05 U06 U12 resume a pending row with SQL history and a linked missing value',
    (t) async {
      write('CREATE TABLE Grades(Score REAL PRIMARY KEY, Label TEXT)');
      write("INSERT INTO Grades VALUES(8.5,'same')");
      write("INSERT INTO Grades VALUES(9.0,'same')");
      write(
        'CREATE TABLE Application(ID INTEGER PRIMARY KEY, Name TEXT, Grade REAL NOT NULL REFERENCES Grades(Score))',
      );
      write("INSERT INTO Application VALUES(1,'Aa',8.5)");
      write("INSERT INTO Application VALUES(2,'Bb',9.0)");
      write("INSERT INTO Application VALUES(3,'Cc',8.5)");
      await mount(t);
      await type(t, find.byType(TextField), 'SELECT 41;');
      await tip(t, 'Run');
      await type(t, find.byType(TextField), 'SELECT 77;');
      await tap(t, 'Design');
      await tap(t, 'Application');
      await tap(t, 'Add Row');
      await type(t, valueInput, 'Sam');
      await keyboardStep(t);
      expect(find.text('Row 4 needs Grade'), findsNothing);
      expect(find.text('3 saved · 1 new'), findsOneWidget);
      final key = designer(t).widget.chat;
      expect(find.text('Choose From Grades'), findsOneWidget);
      await tap(t, 'Cancel');
      await tip(t, 'Back');
      await tap(t, 'SQL');
      await tip(t, 'New Chat');
      await tap(t, 'Design');
      await tap(t, 'Application');
      expect(find.text('Sam'), findsNothing);
      expect(data('SELECT Name FROM Application'), hasLength(3));
      await tip(t, 'Back');
      await tap(t, 'SQL');
      await tip(t, 'Menu');
      await tap(t, db.recent().firstWhere((v) => v['id'] == key)['title']);
      await tap(t, 'Design · Ground');
      expect(designer(t).widget.chat, key);
      await tap(t, 'Sam');
      await press(t, find.bySemanticsLabel(RegExp('Grade, row 4')));
      expect(find.text('Choose From Grades'), findsOneWidget);
      expect(find.text('same'), findsNWidgets(2));
      await tap(t, 'Score · 8.5');
      expect(find.text('SQL'), findsNothing);
      expect(find.text('Copy SQL'), findsNothing);
      expect(data('SELECT count(*) FROM Application'), [3]);
      await tap(t, 'Save');
      expect(data("SELECT Grade FROM Application WHERE Name='Sam'"), [8.5]);
      expect(find.byTooltip('Fit All Tables'), findsOneWidget);
      await tap(t, 'SQL');
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'SELECT 77;',
      );
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'B18 U07 undo conflict addresses 8.5 even though 9.0 has its old index',
    (t) async {
      write('CREATE TABLE Grades(Score REAL PRIMARY KEY,Label TEXT)');
      write("INSERT INTO Grades VALUES(8.5,'First')");
      write("INSERT INTO Grades VALUES(9.0,'Second')");
      write('CREATE TABLE Application(Grade REAL REFERENCES Grades(Score))');
      write('INSERT INTO Application VALUES(8.5)');
      await openTable(t, 'Grades');
      await tap(t, 'First');
      await tap(t, 'Delete Row');
      expect(find.text('First'), findsNothing);
      expect(find.text('Second'), findsOneWidget);
      await tap(t, 'Save');
      await press(t, find.textContaining('Undo Deletion'));
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
      expect(valueInput, findsNothing);
      expect(data('SELECT Score FROM Grades ORDER BY Score'), [8.5, 9.0]);
      expect(data('SELECT Grade FROM Application'), [8.5]);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'B14 U08 U09 default ID is optional, key conflict explained, two named drafts remain separate',
    (t) async {
      await mount(t);
      await createFromActions(t);
      await type(t, find.byType(TextField).first, 'FirstTable');
      await defineId(t);
      await tap(t, 'Add Column');
      await type(t, find.byType(TextField).last, 'Name');
      await tip(t, 'Options For Name');
      await tap(t, 'Primary Key');
      expect(
        find.textContaining('ID is already the primary key'),
        findsOneWidget,
      );
      await tip(t, 'Options For ID');
      await tap(t, 'Delete Column');
      expect(designer(t).fields(designer(t).selected!).single['name'], 'Name');
      await tip(t, 'Back');
      await tap(t, 'Design');
      await tap(t, 'New Table');
      await type(t, find.byType(TextField).first, 'SecondTable');
      expect(
        designer(t).creations.map((v) => v['table']),
        containsAll(['FirstTable', 'SecondTable']),
      );
      expect(find.text('Discard table draft'), findsNothing);
      await tip(t, 'Back');
      expect(
        designer(t).creations.map((v) => v['table']),
        containsAll(['FirstTable', 'SecondTable']),
      );
      expect(
        data(
          "SELECT name FROM sqlite_master WHERE name IN ('FirstTable','SecondTable')",
        ),
        isEmpty,
      );
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'B13 U11 U14 210 records use bounded pages, one anchored action and a read-only comparison',
    (t) async {
      write('CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT,Grade TEXT)');
      db.withDb(pid, (d) {
        for (int i = 1; i <= 210; i++) {
          d.execute('INSERT INTO School VALUES(?,?,?)', [i, 'Student $i', 'A']);
        }
      });
      await openTable(t, 'School');
      expect(find.text('Student 1'), findsOneWidget);
      final add = find.text('Add Row');
      expect(add.hitTestable(), findsNothing);
      final first = t.getRect(add);
      await t.ensureVisible(find.text('Student 16'));
      await t.settleOrbit();
      expect(t.getRect(add).top, lessThan(first.top));
      await t.ensureVisible(add);
      await t.settleOrbit();
      expect(add.hitTestable(), findsOneWidget);
      await tip(t, 'Next Rows');
      expect(find.text('Student 17'), findsOneWidget);
      expect(find.text('Student 1'), findsNothing);
      await tip(t, 'Compare Rows');
      expect(find.byType(SheetViewport), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tip(t, 'Back');
      expect(find.text('Student 17'), findsOneWidget);
      await tap(t, 'Add Row');
      await type(t, valueInput, 'Uncommitted');
      await keyboardStep(t);
      expect(data('SELECT COUNT(*) FROM School'), [210]);
      expect(find.text('210 saved · 1 new'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'B10 U10 Restore names the archived owner and does not submit the draft',
    (t) async {
      db.chatId = uid();
      db.state(pid, {'draft': 'SELECT 4831;', 'draftTarget': pid});
      final title = db.recent().single['title'] as String;
      db.create('Other');
      db.manage(pid, 'archive');
      await mount(t);
      await tip(t, 'Menu');
      await tap(t, title);
      await tap(t, 'Restore Database · Ground');
      expect(databaseLabel('Ground'), findsWidgets);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'SELECT 4831;',
      );
      expect(repo.submits, 0);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'B13 B19 U11 one persistent add, real selection and scroll through six width boundaries',
    (t) async {
      write('CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT,Grade TEXT)');
      db.withDb(pid, (d) {
        for (int i = 1; i <= 10; i++) {
          d.execute('INSERT INTO School VALUES(?,?,?)', [i, 'Name $i', 'B']);
        }
      });
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 810);
      addTearDown(t.view.reset);
      await openTable(t, 'School');
      await tap(t, 'Add Row');
      await type(t, valueInput, 'Student');
      final input = t.widget<TextField>(valueInput).controller!;
      input.selection = const TextSelection(baseOffset: 1, extentOffset: 4);
      for (final width in <double>[390, 599, 600, 839, 840, 1199, 1200, 390]) {
        t.view.physicalSize = Size(width, 810);
        t.view.viewInsets = FakeViewPadding(bottom: width == 840 ? 420 : 300);
        await t.settleOrbit();
        expect(t.widget<TextField>(valueInput).controller, same(input));
        expect(input.text, 'Student');
        expect(
          input.selection,
          const TextSelection(baseOffset: 1, extentOffset: 4),
        );
        expect(find.text('Add Row'), findsOneWidget);
        expect(valueInput.hitTestable(), findsOneWidget);
        expect(find.text('Save').hitTestable(), findsOneWidget);
        debugPrint(
          'B19 width=$width add=${t.getRect(find.text("Add Row"))} save=${t.getRect(find.text("Save"))}',
        );
        expect(t.takeException(), isNull);
      }
      await keyboardStep(t);
      expect(data('SELECT count(*) FROM School'), [10]);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'B17 Next retains the active input client and keeps each field above the keyboard',
    (t) async {
      write(
        'CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT,Roll TEXT,Grade TEXT)',
      );
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 810);
      addTearDown(t.view.reset);
      await openTable(t, 'School');
      await tap(t, 'Add Row');
      final field = find.descendant(
        of: valueInput,
        matching: find.byType(EditableText),
      );
      final original = t.state<EditableTextState>(field);
      for (final item in [('Name', 'Sam'), ('Roll', '41'), ('Grade', 'A')]) {
        expect(designer(t).editing!['col'], item.$1);
        expect(t.state<EditableTextState>(field), same(original));
        expect(
          t.widget<TextField>(valueInput).focusNode!.hasPrimaryFocus,
          isTrue,
        );
        for (final height in [300.0, 0.0, 330.0]) {
          t.view.viewInsets = FakeViewPadding(bottom: height);
          await t.settleOrbit();
          expect(field.hitTestable(), findsOneWidget);
          expect(
            t.getRect(field).bottom,
            lessThan(t.getRect(find.text('Add Row')).top),
          );
        }
        await type(t, valueInput, item.$2);
        expect(
          t.widget<TextField>(valueInput).textInputAction,
          item.$1 == 'Grade' ? TextInputAction.done : TextInputAction.next,
        );
        await keyboardStep(t);
      }
      expect(data('SELECT COUNT(*) FROM School'), [0]);
      t.view.viewInsets = FakeViewPadding();
      await t.settleOrbit();
      await tap(t, 'Save');
      expect(data("SELECT Name||Roll||Grade FROM School"), ['Sam41A']);
      await t.pumpWidget(const SizedBox());
    },
  );
}
