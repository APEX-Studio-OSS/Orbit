import 'support/settle.dart';
import 'support/interface.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/main.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/data/catalog.dart';
import 'workspace_test.dart' show Local;

void main() {
  late Directory root;
  late Local repo;
  setUp(() {
    root = Directory.systemTemp.createTempSync();
    repo = Local(root.path);
  });
  tearDown(() => root.deleteSync(recursive: true));
  Future<void> mount(WidgetTester t) async {
    // New Chat requests the Android IME through the activity even with a
    // simulated text client. Its insets are physical pixels. Retain the
    // device density for this 393 x 850 logical fixture on a live binding.
    t.view.resetDevicePixelRatio();
    final ratio = t.binding is LiveTestWidgetsFlutterBinding
        ? t.view.devicePixelRatio
        : 1.0;
    t.view.physicalSize = const Size(393, 850) * ratio;
    t.view.devicePixelRatio = ratio;
    addTearDown(t.view.reset);
    await t.pumpWidget(Orbit(repo));
    await t.settleOrbit();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    // A live Android route can still be waiting for an async state flush
    // even when its transition has no scheduled animation frame.
    for (var n = 0; n < 40 && f.evaluate().isEmpty; n++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(f, findsWidgets);
    await Scrollable.ensureVisible(t.element(f.last), alignment: .5);
    await t.settleOrbit();
    // Returning to SQL and starting an empty chat can both await a
    // workspace flush. The header stays laid out while input is guarded.
    // Wait for a real hit at its center before each distinct activation.
    for (int i = 0; i < 60 && f.last.hitTestable().evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(f.last.hitTestable(), findsOneWidget);
    await t.tap(f.last);
    await t.settleOrbit();
  }

  testWidgets(
    'START no setup, cancelled creation and fresh launch without seed',
    (t) async {
      await mount(t);
      expect(find.text('Welcome to Orbit'), findsNothing);
      expect(find.text('Make Orbit Yours'), findsNothing);
      expect(t.testTextInput.isVisible, isFalse);
      expect(find.byTooltip('Run'), findsOneWidget);
      Future<void> manager() async {
        await openDatabases(t);
        await tap(t, find.bySemanticsLabel('Create Database'));
      }

      await manager();
      await t.binding.handlePopRoute();
      await t.settleOrbit();
      await t.pumpWidget(const SizedBox());
      await mount(t);
      expect(find.text('Welcome to Orbit'), findsNothing);
      final db = Store(root.path);
      expect(db.projects(), isEmpty);
      db.close();
      await manager();
      await t.enterText(find.byType(TextField).last, 'Alpha');
      await tap(t, find.text('Create Database'));
      // Successful creation selects the new owner and dismisses Databases.
      // Exercise Back against a real directory, never against the root app.
      await expectDatabase(t, 'Alpha');
      await openDatabases(t);
      expect(find.bySemanticsLabel('Create Database'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.settleOrbit();
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      for (final label in [
        'Practice',
        'Saved queries',
        'School',
        'Expand editor',
        'Save query',
        'Diagnostics',
        'Reduce transparency',
      ]) {
        expect(find.text(label), findsNothing);
        expect(find.byTooltip(label), findsNothing);
      }
      await tap(t, find.text('Design'));
      await tap(t, find.text('New Table'));
      expect(find.text('Table Name'), findsOneWidget);
      expect(find.text('Column Name'), findsOneWidget);
      expect(find.text('id'), findsNothing);
      await tap(t, find.byTooltip('Back'));
      expect(find.byTooltip('New Chat'), findsOneWidget);
      await tap(t, find.text('SQL'));
      for (var attempt = 1; attempt <= 2; attempt++) {
        await tap(t, find.byTooltip('New Chat'));
        final field = find.byType(TextField);
        for (var i = 0; i < 60; i++) {
          if (field.evaluate().length == 1 &&
              t.widget<TextField>(field).focusNode?.hasFocus == true) {
            break;
          }
          await t.pump(const Duration(milliseconds: 50));
        }
        final composer = t.widget<TextField>(field);
        expect(composer.focusNode!.hasFocus, isTrue);
        expect(composer.controller!.text, isEmpty);
        debugPrint(
          'START activation=$attempt dpr=${t.view.devicePixelRatio} '
          'nativeInset=${t.view.viewInsets.bottom} focused=true',
        );
      }
      final after = Store(root.path);
      expect(after.recent(), isEmpty);
      after.close();
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'USE and GUI switch preserve mixed history in one chat; fresh start and search reopen',
    (t) async {
      final db = Store(root.path);
      db.create('North');
      db.create('South', select: false);
      await mount(t);
      final input = find.byType(TextField);
      Future<void> run(String sql) async {
        await t.enterText(input, sql);
        await t.pump();
        await tap(t, find.byTooltip('Run'));
      }

      await run('SELECT 112 AS metric');
      await run('USE South;');
      expect(find.text('Switched to South'), findsOneWidget);
      expect(databaseLabel('South'), findsOneWidget);
      expect(t.widget<TextField>(input).controller!.text, isEmpty);
      await run('SELECT 413 AS metric');
      await run('SELECT * FROM MissingTable;');
      await openDatabases(t);
      await tap(t, find.text('North'));
      await expectDatabase(t, 'North');
      expect(find.text('Switched to North'), findsOneWidget);
      expect(find.byTooltip('Edit query'), findsNothing);
      await tap(t, find.text('Return SQL To Draft'));
      expect(find.text('Use In Another Database?'), findsOneWidget);
      await tap(t, find.text('Cancel'));
      await t.enterText(input, 'SELECT 900');
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpWidget(const SizedBox());
      await mount(t);
      expect(find.text('SELECT 900'), findsNothing);
      await tap(t, find.byTooltip('Menu'));
      await tap(t, find.byTooltip('Search Chats'));
      await t.enterText(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == 'Search Chats',
        ),
        '413',
      );
      await t.pump(const Duration(milliseconds: 300));
      await t.settleOrbit();
      await tap(t, find.text('Query In North'));
      expect(find.text('SELECT 900'), findsOneWidget);
      expect(db.recent(), hasLength(1));
      expect(db.activity().values.single, 4);
      db.close();
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'IME composition prevents submit; multiline paste grows, scrolls and shrinks',
    (t) async {
      final db = Store(root.path);
      db.create('Input');
      await mount(t);
      final field = find.byType(TextField);
      await t.showKeyboard(field);
      final controller = t.widget<TextField>(field).controller!;
      t.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'SELECT 6',
          selection: TextSelection.collapsed(offset: 6),
          composing: TextRange(start: 0, end: 6),
        ),
      );
      await t.pump();
      expect(controller.value.composing, const TextRange(start: 0, end: 6));
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.settleOrbit();
      expect(db.activity(), isEmpty);
      expect(controller.text, 'SELECT 6');
      await t.enterText(field, 'SELECT');
      await t.settleOrbit();
      final small = t.getSize(field).height;
      final text = List.filled(12, 'SELECT 1').join('\n');
      await t.enterText(field, text);
      await t.settleOrbit();
      expect(t.widget<TextField>(field).maxLines, 6);
      expect(t.getSize(field).height, greaterThan(small));
      expect(controller.selection.extentOffset, text.length);
      await t.enterText(field, '');
      await t.settleOrbit();
      expect(t.getSize(field).height, small);
      db.close();
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Broken catalog stays in recovery and never enters setup', (
    t,
  ) async {
    final file = File('${root.path}/catalog.db')
      ..writeAsStringSync('corrupt fixture');
    await mount(t);
    expect(find.text('Reopen Workspace'), findsOneWidget);
    expect(find.text('Welcome to Orbit'), findsNothing);
    expect(file.readAsStringSync(), 'corrupt fixture');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Retired reset and backup controls cannot dispatch erasure', (
    t,
  ) async {
    final db = Store(root.path);
    final id = db.create('Keep');
    db.close();
    await mount(t);
    const picker = MethodChannel('com.orbit.apex/documents');
    var saves = 0;
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(picker, (call) async {
      if (call.method == 'save') {
        saves++;
        throw PlatformException(
          code: 'file',
          message: 'No space in destination',
        );
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
    await tap(t, find.byTooltip('Menu'));
    expect(find.text('Profile'), findsNothing);
    await tap(t, find.text('Settings'));
    expect(find.text('Delete All Local Data'), findsNothing);
    expect(find.text('Back up first'), findsNothing);
    expect(find.text('Save Orbit backup'), findsNothing);
    expect(saves, 0);
    expect(find.text('Erase permanently'), findsNothing);
    await t.binding.handlePopRoute();
    await t.settleOrbit();
    await t.pumpWidget(const SizedBox());
    final reopened = Store(root.path);
    expect(reopened.projects().single['id'], id);
    expect(reopened.home()['diagnostic'], isNull);
    reopened.close();
  });

  testWidgets('Workspace contrast, labelled targets and keyboard focus', (
    t,
  ) async {
    final db = Store(root.path);
    db.create('Keyboard');
    db.close();
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    await mount(t);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(t, meetsGuideline(textContrastGuideline));
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await t.settleOrbit();
    await expectLater(t, meetsGuideline(textContrastGuideline));
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.settleOrbit();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.settleOrbit();
    expect(find.text('Databases'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.settleOrbit();
    expect(find.text('Databases'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Open drawer intercepts Android Back before the workspace route',
    (t) async {
      final db = Store(root.path);
      db.create('Library');
      db.close();
      await mount(t);
      await t.enterText(find.byType(TextField), 'SELECT 41');
      await tap(t, find.byTooltip('Menu'));
      final route = ModalRoute.of(t.element(find.text('Databases')))!;
      expect(route.popDisposition, RoutePopDisposition.doNotPop);
      await t.binding.handlePopRoute();
      for (
        var n = 0;
        n < 40 && find.text('Databases').evaluate().isNotEmpty;
        n++
      ) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.settleOrbit();
      expect(find.text('Databases'), findsNothing);
      expect(find.text('SELECT 41'), findsOneWidget);
      expect(route.popDisposition, RoutePopDisposition.bubble);
      await t.pumpWidget(const SizedBox());
    },
  );
}
