import 'support/settle.dart';
import 'support/interface.dart';
import 'support/school.dart';
import 'dart:async';
import 'package:orbit/data/catalog.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/engine/worker.dart';
import 'package:orbit/main.dart';

class ControlledRepository extends Repository {
  ControlledRepository(super.root);
  bool failSaves = false;
  int historyPages = 0;
  Completer<void>? blockedSave;
  int submits = 0;
  Completer<void>? delayedSubmit;
  Completer<void>? delayedHistory;
  @override
  Future<dynamic> call(String op, String pid, [Json data = const {}]) async {
    if (op == 'state' && blockedSave != null) {
      final barrier = blockedSave!;
      blockedSave = null;
      await barrier.future;
      throw const Problem('Failed write', 13);
    }
    if (op == 'history' && (data['offset'] ?? 0) > 0) historyPages++;
    if (op == 'state' && failSaves) throw const Problem('Storage full', 13);
    if (op == 'submit') {
      submits++;
      final wait = delayedSubmit;
      if (wait != null) {
        await wait.future;
        throw const Problem('Storage full', 13);
      }
    }
    final result = Job(root, op, pid, data, 0).run();
    if (op == 'history' && delayedHistory != null) await delayedHistory!.future;
    return result;
  }
}

void main() {
  final seed = File('test/fixtures/school.sql').readAsStringSync();
  late Directory dir;
  late ControlledRepository repo;
  late String first;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('orbit-widget-');
    repo = ControlledRepository(dir.path);
    final store = Store(dir.path);
    store.create('Other');
    first = school(store, seed);
    store.close();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.pump();
    await tester.ensureVisible(target.first);
    await tester.tap(target.first);
    await tester.settleOrbit();
  }

  testWidgets(
    'delayed failure, Back and retry preserve two independent projects',
    (t) async {
      final initial = Store(dir.path);
      final other = initial.projects().firstWhere(
        (p) => p['name'] == 'Other',
      )['id'];
      initial.chatId = uid();
      initial.state(other, {'draft': 'SELECT 22'});
      initial.close();
      await t.pumpWidget(Orbit(repo));
      await t.settleOrbit();
      final wait = Completer<void>();
      repo.blockedSave = wait;
      final input = find.byType(TextField);
      await t.enterText(input, 'SELECT 10');
      await t.pump(const Duration(milliseconds: 220));
      await t.enterText(input, 'SELECT 11');
      repo.failSaves = true;
      await t.tap(find.byTooltip('Menu'));
      for (
        int i = 0;
        i < 20 && find.text('Databases').hitTestable().evaluate().isEmpty;
        i++
      ) {
        await t.pump(const Duration(milliseconds: 60));
      }
      await t.tap(find.text('Databases'));
      await t.pump();
      expect(find.text('Other'), findsNothing);
      wait.complete();
      await t.settleOrbit();
      expect(find.text('School'), findsOneWidget);
      expect(
        find.text('Draft unsaved. Retry before leaving Orbit.'),
        findsOneWidget,
      );
      await t.binding.handlePopRoute();
      await t.settleOrbit();
      expect(find.text('Keep Orbit Open'), findsOneWidget);
      repo.failSaves = false;
      await tap(t, find.text('Retry Save'));
      await openDatabases(t);
      await tap(t, find.text('Other'));
      expect(t.widget<TextField>(input).controller!.text, isEmpty);
      await tap(t, find.byTooltip('Run'));
      expect(find.text('Change draft database?'), findsNothing);
      expect(repo.submits, 0);
      await openDatabases(t);
      await tap(t, find.text('School'));
      expect(t.widget<TextField>(input).controller!.text, 'SELECT 11');
      await t.pumpWidget(const SizedBox());
      final disk = Store(dir.path);
      expect(disk.recent(), hasLength(2));
      for (final c in disk.recent()) {
        disk.chatId = c['id'];
        expect(
          disk.home(reopen: true)['state']['draft'],
          c['target'] == other ? 'SELECT 22' : 'SELECT 11',
        );
      }
      disk.close();
    },
  );

  testWidgets('failed A stays recoverable while nonempty B survives restart', (
    t,
  ) async {
    await t.pumpWidget(Orbit(repo));
    await t.settleOrbit();
    repo.delayedSubmit = Completer<void>();
    final input = find.byType(TextField);
    await t.enterText(input, 'SELECT 12');
    await tap(t, find.byTooltip('Run'));
    expect(t.widget<TextField>(input).readOnly, isTrue);
    t.widget<TextField>(input).controller!.text = 'SELECT 13';
    repo.delayedSubmit!.complete();
    await t.pump(const Duration(milliseconds: 500));
    await t.settleOrbit();
    await t.pumpWidget(const SizedBox());
    final store = Store(dir.path);
    store.chatId = store.recent().single['id'];
    final state = store.home(reopen: true)['state'];
    expect(state['held'], ['SELECT 12']);
    expect(state['draft'], 'SELECT 13');
    expect(repo.submits, 1);
    store.close();
  });

  testWidgets(
    'earlier page ignores duplicate taps and late delivery after switching',
    (t) async {
      final db = Store(dir.path);
      db.chatId = uid();
      for (var i = 0; i < 24; i++) {
        db.record(
          first,
          Attempt(
            uid(),
            'SELECT $i',
            result: Grid(
              ['n'],
              [
                [i],
              ],
            ),
          ),
        );
      }
      db.close();
      await t.pumpWidget(Orbit(repo));
      await t.settleOrbit();
      await tap(t, find.byTooltip('Menu'));
      await tap(t, find.text('Query In School'));
      repo.delayedHistory = Completer<void>();
      final page = find.text('Earlier Queries');
      final list = find.byWidgetPredicate((w) => w is ListView && w.reverse);
      final scroll = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      await t.scrollUntilVisible(page, 460, scrollable: scroll, maxScrolls: 45);
      await t.settleOrbit();
      await tap(t, page);
      await tap(t, page);
      expect(repo.historyPages, 1);
      await tap(t, find.byTooltip('New Chat'));
      await openDatabases(t);
      await tap(t, find.text('Other'));
      repo.delayedHistory!.complete();
      await t.settleOrbit();
      await expectDatabase(t, 'Other');
      expect(find.text('Switched to Other'), findsNothing);
      expect(page, findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'failed save blocks switching until the latest draft has been written',
    (tester) async {
      await tester.pumpWidget(Orbit(repo));
      await tester.settleOrbit();
      repo.failSaves = true;
      await tester.enterText(find.byType(TextField), 'SELECT 7');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.settleOrbit();
      await openDatabases(tester);
      expect(find.text('Other'), findsNothing);
      expect(find.text('School'), findsOneWidget);
      expect(
        find.text('Draft unsaved. Retry before leaving Orbit.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'SELECT 8');
      repo.failSaves = false;
      await tap(tester, find.text('Retry'));
      await openDatabases(tester);
      await tap(tester, find.text('Other'));
      expect(find.text('Other'), findsOneWidget);
      final store = Store(dir.path);
      store.chatId = store.recent().single['id'];
      final state = store.home(reopen: true)['state'];
      expect(state['parkedSql'][first]['draft'], 'SELECT 8');
      expect(state['draftTarget'], isNot(first));
      store.close();
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'after submission A fails an intentional empty B remains empty on restart',
    (tester) async {
      await tester.pumpWidget(Orbit(repo));
      await tester.settleOrbit();
      repo.delayedSubmit = Completer<void>();
      final input = find.byType(TextField);
      await tester.enterText(input, 'SELECT 9');
      await tester.pump();
      await tester.tap(find.byTooltip('Run'));
      await tester.settleOrbit();
      expect(tester.widget<TextField>(input).readOnly, isTrue);
      tester.widget<TextField>(input).controller!.clear();
      repo.delayedSubmit!.complete();
      await tester.settleOrbit();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(Orbit(repo));
      await tester.settleOrbit();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(find.byTooltip('Unsaved Statements'), findsNothing);
      await tap(tester, find.byTooltip('Menu'));
      await tap(tester, find.text('Unsent Statements'));
      expect(find.byTooltip('Unsaved Statements'), findsOneWidget);
      await tap(tester, find.byTooltip('Unsaved Statements'));
      expect(find.text('Edit SQL'), findsOneWidget);
      await tap(tester, find.text('Discard'));
      await tap(tester, find.text('Discard').last);
      expect(find.byTooltip('Unsaved Statements'), findsNothing);
      expect(repo.submits, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('late refresh cannot replace another database history', (
    tester,
  ) async {
    await tester.pumpWidget(Orbit(repo));
    await tester.settleOrbit();
    repo.delayedHistory = Completer<void>();
    expect(find.byTooltip('Save query'), findsNothing);
    await tester.enterText(find.byType(TextField), 'SELECT 412 AS uniqueValue');
    await tap(tester, find.byTooltip('Run'));
    await tap(tester, find.byTooltip('New Chat'));
    expect(find.byTooltip('Stop'), findsOneWidget);
    repo.delayedHistory!.complete();
    await tester.settleOrbit();
    expect(find.text('412'), findsOneWidget);
    await tap(tester, find.byTooltip('New Chat'));
    await openDatabases(tester);
    await tap(tester, find.text('Other'));
    await expectDatabase(tester, 'Other');
    expect(find.text('Switched to Other'), findsNothing);
    expect(find.text('412'), findsNothing);
    expect(find.text('4 rows'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'short keyboard viewport retains the same input and static database name',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(640, 320);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(Orbit(repo));
      await tester.settleOrbit();
      await tester.enterText(find.byType(TextField), 'SELECT ');
      final before = tester.state<EditableTextState>(
        find.descendant(
          of: find.byType(TextField),
          matching: find.byType(EditableText),
        ),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      await tester.settleOrbit();
      expect(
        tester.state<EditableTextState>(
          find.descendant(
            of: find.byType(TextField),
            matching: find.byType(EditableText),
          ),
        ),
        same(before),
      );
      expect(tester.testTextInput.isVisible, isTrue);
      expect(find.byTooltip('Expand editor'), findsNothing);
      expect(find.text('*'), findsNothing);
      expect(databaseLabel('School').hitTestable(), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'SELECT *');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'SELECT *',
      );
      expect(find.byTooltip('Run').hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
