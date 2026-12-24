import 'support/settle.dart';
import 'support/interface.dart';
import 'support/school.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/main.dart';
import 'package:orbit/engine/worker.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/data/store.dart';

class Local extends Repository {
  Local(super.root);
  @override
  Future<dynamic> call(String op, String pid, [Json data = const {}]) async =>
      Job(root, op, pid, data, 0).run();
}

void main() {
  final seed = File('test/fixtures/school.sql').readAsStringSync();
  late Directory dir;
  late Local repo;
  setUp(() {
    dir = Directory.systemTemp.createTempSync();
    repo = Local(dir.path);
    final db = Store(dir.path);
    school(db, seed);
    db.close();
  });
  tearDown(() => dir.deleteSync(recursive: true));
  for (final size in const [
    Size(320, 640),
    Size(393, 850),
    Size(640, 360),
    Size(800, 1080),
    Size(1190, 800),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'SQL, Design, direct creation and accessibility $size × $scale',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
                disableAnimations: scale == 2,
                platformBrightness: scale == 2
                    ? Brightness.dark
                    : Brightness.light,
              ),
              child: Orbit(repo),
            ),
          );
          await tester.settleOrbit();
          expect(
            find.byTooltip('Run'),
            findsOneWidget,
            reason: tester
                .widgetList<Text>(find.byType(Text))
                .map((e) => e.data)
                .join('|'),
          );
          expect(
            tester.getSize(find.byTooltip('Run')).height,
            greaterThanOrEqualTo(48),
          );
          expect(
            tester
                .getSemantics(find.byKey(const ValueKey('primary-Run')))
                .getSemanticsData()
                .label,
            'Run',
          );
          await tester.tap(find.text('Design'));
          await tester.settleOrbit();
          expect(find.text('Relationships'), findsNothing);
          expect(find.text('Inner'), findsNothing);
          expect(find.byTooltip('Fit All Tables'), findsOneWidget);
          expect(
            find.byTooltip('Move students'),
            findsWidgets,
            reason: tester
                .widgetList<Text>(find.byType(Text))
                .map((x) => x.data)
                .join('|'),
          );
          expect(find.text('Build query'), findsNothing);
          await tester.tap(find.text('SQL').first);
          await tester.settleOrbit();
          await createFromActions(tester);
          await tester.settleOrbit();
          expect(find.text('Import CSV'), findsNothing);
          expect(find.text('SQL tools'), findsNothing);
          expect(find.text('ID'), findsNothing);
          await tester.enterText(find.byType(TextField).first, 'Notes');
          await defineId(tester);
          await tester.showKeyboard(find.byType(TextField).first);
          await tester.testTextInput.receiveAction(TextInputAction.next);
          await tester.settleOrbit();
          await tester.enterText(find.byType(TextField).last, 'Title');
          await tester.settleOrbit();
          final submit = find.widgetWithText(TextButton, 'Create Table');
          await tester.ensureVisible(submit);
          await tester.settleOrbit();
          await tester.tap(submit);
          await tester.settleOrbit();
          expect(find.textContaining('SQL preview'), findsNothing);
          expect(find.text('Review change'), findsNothing);
          final check = Store(dir.path);
          expect(
            (check.home()['tables'] as List<Relation>)
                .singleWhere((r) => r.name == 'Notes')
                .fields
                .map((f) => f.name)
                .toList(),
            ['ID', 'Title'],
          );
          check.close();
          expect(find.byTooltip('Run'), findsNothing);
          await revealControl(tester, find.text('SQL'));
          expect(find.byTooltip('Run'), findsOneWidget);
          if (size.width == 640) {
            await tester.enterText(find.byType(TextField), 'SELECT 1');
            tester.view.viewInsets = const FakeViewPadding(bottom: 186);
            await tester.settleOrbit();
            expect(find.byTooltip('Run').hitTestable(), findsOneWidget);
          }
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }
  testWidgets(
    'Long results keep a short inline preview and expandable snapshot',
    (tester) async {
      await tester.pumpWidget(Orbit(repo));
      await tester.settleOrbit();
      await tester.enterText(
        find.byType(TextField),
        'SELECT a.name AS student, b.id AS partner FROM students a CROSS JOIN students b',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Run'));
      await tester.settleOrbit();
      expect(find.text('9 rows'), findsOneWidget);
      expect(find.textContaining('Preview truncated'), findsNothing);
      final expand = find.text('Expand all 9 rows');
      await tester.ensureVisible(expand);
      await tester.tap(expand);
      await tester.settleOrbit();
      expect(find.text('9 rows · Snapshot'), findsOneWidget);
      expect(find.text('Copy Result'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Keyboard submit, cancel, and review expiration on lifecycle and draft changes',
    (tester) async {
      await tester.pumpWidget(Orbit(repo));
      await tester.settleOrbit();
      final input = find.byType(TextField);
      await tester.enterText(input, 'SELECT 42');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.settleOrbit();
      expect(find.text('1 row'), findsOneWidget);
      await tester.enterText(
        input,
        'UPDATE scores SET marks=95 WHERE id IN (1,2);',
      );
      Future<void> start() async {
        await tester.pump();
        await tester.tap(find.byTooltip('Run'));
        await tester.settleOrbit();
        expect(find.text('Update 2 rows'), findsOneWidget);
        expect(find.text('Review change'), findsNothing);
      }

      await start();
      await tester.tap(find.text('Cancel'));
      await tester.settleOrbit();
      await start();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.tap(find.text('Update 2 rows'));
      await tester.settleOrbit();
      await start();
      final controller = tester.widget<TextField>(input).controller!;
      controller.text = 'SELECT 1';
      await tester.tap(find.text('Update 2 rows'));
      await tester.settleOrbit();
      await tester.enterText(
        input,
        'UPDATE scores SET marks=95 WHERE id IN (1,2);',
      );
      await start();
      await tester.tap(find.text('Update 2 rows'));
      await tester.settleOrbit();
      final store = Store(dir.path);
      final pid = store.preference('active')!;
      expect(store.history(pid).length, 3);
      expect(
        store.withDb(
          pid,
          (db) => db.select('SELECT rev FROM _orbit_identity').first['rev'],
        ),
        1,
      );
      store.close();
      await tester.pumpWidget(const SizedBox());
    },
  );
}
