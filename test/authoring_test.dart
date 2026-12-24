import 'support/settle.dart';
import 'support/interface.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'support/fix1/transfer.dart';
import 'support/fix1/query.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/engine/execution.dart';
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
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(393, 850);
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

  Future<void> next(WidgetTester t) async {
    await t.testTextInput.receiveAction(TextInputAction.next);
    await t.settleOrbit();
  }

  testWidgets(
    'rendered row editor preserves integer in BLOB affinity and untouched NULL through restore',
    (t) async {
      apply(
        'CREATE TABLE labs(id INTEGER PRIMARY KEY,note TEXT,points BLOB,a TEXT,b TEXT)',
      );
      apply("INSERT INTO labs VALUES (1,'before',42,NULL,'')");
      void verify(String note) {
        final values = store
            .withDb(
              pid,
              (db) => read(
                db,
                Statement('SELECT note,points,typeof(points),a,b FROM labs'),
              ),
            )
            .rows
            .single;
        expect(values, [note, 42, 'integer', null, '']);
      }

      verify('before');
      await mount(t);
      await openTable(t, 'labs');
      await button(t, 'before');
      await button(t, 'before');
      await keyboardStep(t);
      verify('before');
      expect(
        t.widget<TextButton>(find.widgetWithText(TextButton, 'Save')).onPressed,
        isNull,
      );
      await button(t, 'before');
      await t.enterText(valueInput, 'after');
      await keyboardStep(t);
      verify('before');
      await button(t, 'Save');
      verify('after');
      await t.pumpWidget(const SizedBox());
      store.close();
      store = Store(root.path);
      expect(store.home()['diagnostic'], isNull);
      verify('after');
      pid = restore(
        store,
        'Restored',
        store.withDb(pid, (db) => exportData(db, 'backup')),
      );
      verify('after');
    },
  );

  testWidgets(
    'rendered composite key form requires each component and never assigns an automatic key',
    (t) async {
      apply(
        'CREATE TABLE codes(code TEXT, number INTEGER, PRIMARY KEY(code,number))',
      );
      await mount(t);
      await openTable(t, 'codes');
      await button(t, 'Add Row');
      expect(find.text('Assign key automatically'), findsNothing);
      await keyboardStep(t);
      expect(find.text('code is required.'), findsOneWidget);
      await t.enterText(valueInput, '001');
      await next(t);
      await keyboardStep(t);
      expect(find.text('number is required.'), findsOneWidget);
      await t.enterText(valueInput, '7');
      await keyboardStep(t);
      await button(t, 'Save');
      expect(
        store
            .withDb(pid, (db) => read(db, Statement('SELECT * FROM codes')))
            .rows
            .single,
        ['001', 7],
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Designer dismiss, copied SQL, editable preview and execution keep the exact TEXT comparison',
    (t) async {
      apply('CREATE TABLE ids(id INTEGER PRIMARY KEY,code TEXT)');
      apply("INSERT INTO ids VALUES(1,'001')");
      apply("INSERT INTO ids VALUES(2,'1')");
      String? copied;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await mount(t);
      final comparison = Query(store.home()['tables'])
        ..filter = 's.code'
        ..value = '001';
      final working = Query.copy(comparison)..value = '1';
      expect(working.sql, isNot(comparison.sql));
      await openTable(t, 'ids');
      await button(t, '001');
      await button(t, '001');
      await t.enterText(valueInput, '0012');
      await keyboardStep(t);
      expect(find.text('Copy SQL'), findsNothing);
      expect(find.text('Open in SQL'), findsNothing);
      expect(copied, isNull);
      await t.pump(const Duration(seconds: 5));
      await t.settleOrbit();
      expect(
        store.withDb(
          pid,
          (db) => db.select('SELECT code FROM ids WHERE id=1').single['code'],
        ),
        '001',
      );
      await tap(t, find.byTooltip('Back'));
      await button(t, 'SQL');
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      await t.enterText(find.byType(TextField), comparison.sql);
      await tap(t, find.byTooltip('Run'));
      await tap(t, find.byTooltip('Copy SQL'));
      expect(copied, contains("s.\"code\" = '001'"));
      final latest = store.history(pid).first;
      expect(latest.sql, copied);
      expect(latest.result!.rows, [
        [1, '001'],
      ]);
      expect(
        latest.result!.rows,
        store
            .withDb(
              pid,
              (db) => read(db, Statement("SELECT * FROM ids WHERE code='001'")),
            )
            .rows,
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Visual books and loans enforce keys and both joins match manual SQL',
    (t) async {
      await mount(t);
      Future<void> integerType() async {
        await button(t, 'Text');
        await button(t, 'Whole Number');
      }

      Future<void> create(
        String name,
        String column, {
        bool integer = false,
      }) async {
        await createFromActions(t);
        await t.enterText(find.byType(TextField).first, name);
        await defineId(t);
        await button(t, 'Add Column');
        await t.enterText(find.byType(TextField).last, column);
        await t.settleOrbit();
        if (integer) {
          await tap(t, find.byTooltip('Options For book_id'));
          await integerType();
          await button(t, 'Link To Another Table');
          await chooseLink(t, 'books', 'ID');
        }
        await button(t, 'Create Table');
      }

      await create('books', 'title');
      await create('loans', 'book_id', integer: true);
      expect(
        store.withDb(
          pid,
          (db) => db.select('PRAGMA foreign_key_list(loans)').single['table'],
        ),
        'books',
      );
      Future<void> addRow(String name, String value) async {
        await openTable(t, name);
        await button(t, 'Add Row');
        if (name == 'loans') {
          await t.pump(const Duration(seconds: 5));
          await t.settleOrbit();
          await tap(t, find.text("O'Brien"));
        } else {
          await t.enterText(valueInput, value);
        }
        if (name == 'books') {
          await keyboardStep(t);
        }
        await button(t, 'Save');
        if (find.byTooltip('Back').evaluate().isNotEmpty) {
          await tap(t, find.byTooltip('Back'));
        }
        if (find.text('SQL').hitTestable().evaluate().isNotEmpty) {
          await button(t, 'SQL');
        }
      }

      await addRow('books', "O'Brien");
      await addRow('books', '001');
      await addRow('loans', '1');
      expect(
        () => store.submit(pid, Statement('INSERT INTO loans VALUES(2,99)')),
        throwsA(isA<Problem>()),
      );
      expect(store.history(pid).first.error, contains('FOREIGN KEY'));
      expect(
        store.withDb(
          pid,
          (db) => db.select('select count(*) from loans').single.values.single,
        ),
        1,
      );
      for (final mode in ['LEFT', 'INNER']) {
        final join = (Query(store.home()['tables'])..mode = mode).sql;
        await t.enterText(find.byType(TextField), join);
        final prior = store.history(pid).length;
        await tap(t, find.byTooltip('Run'));
        final entries = store.history(pid);
        expect(entries.length, prior + 1);
        expect(entries.first.sql, contains('$mode JOIN'));
        final manual = store.withDb(
          pid,
          (db) => read(
            db,
            Statement(
              'SELECT b.*, l.* FROM books b $mode JOIN loans l ON b.id=l.book_id',
            ),
          ),
        );
        expect(entries.first.result!.rows, manual.rows);
        expect(manual.rows, [
          [1, "O'Brien", 1, 1],
          if (mode == 'LEFT') [2, '001', null, null],
        ]);
      }
      await t.pumpWidget(const SizedBox());
    },
  );
}
