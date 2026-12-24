import 'support/settle.dart';
import 'support/interface.dart';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/features/settings/settings.dart';
import 'package:orbit/main.dart';
import 'recovery_widgets_test.dart' show ControlledRepository;

void main() {
  late Directory dir;
  late ControlledRepository repo;
  late Store db;
  late String id;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('orbit-access-');
    db = Store(dir.path);
    id = db.create('Arrow');
    repo = ControlledRepository(dir.path);
  });
  tearDown(() {
    db.close();
    dir.deleteSync(recursive: true);
  });
  void write(String sql) => db.apply(db.submit(id, Statement(sql)) as Review);
  Future<void> click(WidgetTester t, Finder f) async {
    expect(f, findsWidgets);
    await t.ensureVisible(f.last);
    await t.settleOrbit();
    expect(
      f.hitTestable(),
      findsWidgets,
      reason: 'The revealed control must accept a pointer event',
    );
    await t.tap(f.hitTestable().last, kind: PointerDeviceKind.mouse);
    await t.settleOrbit();
  }

  Future<void> press(WidgetTester t, String name) => click(t, find.text(name));
  Future<void> tap(WidgetTester t, String name) =>
      click(t, find.byTooltip(name));
  Future<void> start(WidgetTester t) async {
    await t.pumpWidget(Orbit(repo));
    await t.settleOrbit();
  }

  testWidgets('B22 installed version reaches the right edge of its row', (
    t,
  ) async {
    for (final width in [288.0, 560.0]) {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: width,
                child: AboutSection(
                  info: Future.value({'version': '1.2.3', 'code': 42}),
                  launch: (_) async => fail('Metadata must be noninteractive'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.settleOrbit();
      final version = find.text('1.2.3 (42)');
      await t.ensureVisible(version);
      await t.settleOrbit();
      final row = find.ancestor(of: version, matching: find.byType(Row)).first;
      expect(t.getRect(version).right, closeTo(t.getRect(row).right, 0.5));
      expect(t.widget<Text>(version).textAlign, TextAlign.end);
      expect(
        t.getRect(find.text('Orbit For Android')).right,
        lessThan(t.getRect(version).left),
      );
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'SETTINGS offline privacy and support survive external launch failure',
    (t) async {
      final attempted = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AboutSection(
                info: Future.value(null),
                launch: (key) async {
                  attempted.add(key);
                  throw PlatformException(code: 'offline');
                },
              ),
            ),
          ),
        ),
      );
      await t.settleOrbit();
      await press(t, 'Privacy Policy');
      expect(find.text('Copy Link'), findsOneWidget);
      await press(t, 'Help & Support');
      await press(t, 'Terms & Conditions');
      expect(find.text('Copy Link'), findsNWidgets(3));
      expect(find.textContaining('not available yet'), findsNothing);
      expect(find.text('Coming soon'), findsNothing);
      await click(t, find.textContaining('APEX Studio', findRichText: true));
      expect(find.text('Local privacy information'), findsNothing);
      expect(find.text('Licenses'), findsOneWidget);
      expect(attempted, ['privacy', 'support', 'terms', 'studio']);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'DRAWER search clears, preserves pinned Settings and handles Escape and context clicks',
    (t) async {
      for (final n in [12, 23]) {
        db.chatId = uid();
        db.submit(id, Statement('SELECT $n'));
      }
      await start(t);
      await tap(t, 'Menu');
      expect(find.text('Databases').hitTestable(), findsOneWidget);
      await tap(t, 'Search Chats');
      final field = find.byType(TextField).last;
      await t.enterText(field, 'nothing-matches-this');
      await t.pump(const Duration(milliseconds: 400));
      await t.settleOrbit();
      expect(find.textContaining('Query In Arrow'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.settleOrbit();
      expect(find.text('Databases').hitTestable(), findsOneWidget);
      expect(find.text('Settings').hitTestable(), findsOneWidget);
      final rows = find.text('Query In Arrow');
      expect(rows, findsNWidgets(2));
      await t.tap(
        rows.first,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await t.settleOrbit();
      expect(find.textContaining('Rename'), findsWidgets);
      expect(find.textContaining('Delete'), findsWidgets);
      await t.binding.handlePopRoute();
      await t.settleOrbit();
      expect(db.recent(), hasLength(2));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'MAP POINTER keyboard shift enter, Tab, reverse Tab, Escape, IME and alternate Save',
    (t) async {
      write('CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT,Grade TEXT)');
      write("INSERT INTO School VALUES(1,'Ash','A')");
      await start(t);
      await press(t, 'Design');
      await tap(t, 'Zoom In');
      await tap(t, 'Zoom Out');
      await tap(t, 'Fit All Tables');
      await press(t, 'School');
      await press(t, 'Ash');
      await click(t, find.text('Ash').last);
      final field = valueInput;
      Future<void> key(LogicalKeyboardKey code, {bool shift = false}) async {
        if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyEvent(code);
        if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await t.settleOrbit();
      }

      String current() => t.widget<TextField>(field).controller!.text;
      final caret = t.widget<TextField>(field).controller!.selection;
      expect(caret.isCollapsed, isTrue);
      await key(LogicalKeyboardKey.enter, shift: true);
      expect(current(), 'Ash'.replaceRange(caret.start, caret.end, '\n'));
      await key(LogicalKeyboardKey.escape);
      expect(find.text('Ash'), findsNWidgets(2));
      await click(t, find.text('Ash').last);
      await t.enterText(field, '001');
      await key(LogicalKeyboardKey.tab);
      expect(current(), 'A');
      await key(LogicalKeyboardKey.tab, shift: true);
      expect(current(), '001');
      await key(LogicalKeyboardKey.enter);
      if (field.evaluate().isNotEmpty) {
        await keyboardStep(t);
      }
      expect(
        db.withDb(
          id,
          (d) => d.select('SELECT Name FROM School').single['Name'],
        ),
        'Ash',
      );
      await press(t, 'Save');
      expect(
        db.withDb(
          id,
          (d) => d.select('SELECT Name FROM School').single['Name'],
        ),
        '001',
      );
      await t.pumpWidget(const SizedBox());
    },
  );
}
