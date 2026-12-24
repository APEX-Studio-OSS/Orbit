import 'support/settle.dart';
import 'dart:async';
import 'dart:io';
import 'support/interface.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/features/settings/notices.dart';
import 'package:orbit/main.dart';
import 'recovery_widgets_test.dart' show ControlledRepository;
import 'fix9_windows_test.dart' show fonts, press;

void main() {
  setUpAll(fonts);
  late Directory root;
  late ControlledRepository repo;
  late Store store;
  late GlobalKey key;
  late String pid;
  setUp(() {
    root = Directory.systemTemp.createTempSync('orbit-surfaces');
    repo = ControlledRepository(root.path);
    store = Store(root.path);
    pid = store.create('Arrow');
    key = GlobalKey();
  });
  tearDown(() {
    store.close();
    root.deleteSync(recursive: true);
  });
  Future<void> mount(WidgetTester t, {bool corrupt = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(393, 852);
    addTearDown(t.view.reset);
    if (corrupt) {
      store.close();
      File(
        '${root.path}/catalog.db',
      ).writeAsStringSync('synthetic invalid catalog');
    }
    await t.pumpWidget(RepaintBoundary(key: key, child: Orbit(repo)));
    await t.settleOrbit();
  }

  Future<void> observe(WidgetTester t, String state, Finder anchor) async {
    expect(t.takeException(), isNull);
    expect(anchor.hitTestable(), findsWidgets, reason: state);
    final rect = t.getRect(anchor.hitTestable().first);
    expect(rect.isEmpty, isFalse);
    expect(rect.intersect(t.getRect(find.byKey(key))), rect);
    debugPrint('ORBIT_STATE $state $rect');
    final path = Platform.environment['ORBIT_CAPTURE'];
    if (path == null) return;
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await t.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '$path/state-$state.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
  }

  testWidgets('VISUAL offline catalog recovery leaves original bytes intact', (
    t,
  ) async {
    await mount(t, corrupt: true);
    await observe(t, 'recovery', find.text('Reopen Workspace'));
    expect(
      File('${root.path}/catalog.db').readAsStringSync(),
      'synthetic invalid catalog',
    );
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('SQL VISUAL busy and failed submit keep the editor and query', (
    t,
  ) async {
    await mount(t);
    repo.delayedSubmit = Completer<void>();
    final field = find.byType(TextField);
    await t.enterText(field, 'SELECT 948');
    await press(t, find.byTooltip('Run'));
    expect(t.widget<TextField>(field).readOnly, isTrue);
    await observe(t, 'loading', field);
    repo.delayedSubmit!.complete();
    await t.settleOrbit();
    expect(t.widget<TextField>(field).readOnly, isFalse);
    expect(t.widget<TextField>(field).controller!.text, 'SELECT 948');
    await observe(t, 'error', field);
    expect(repo.submits, 1);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'FORM VISUAL duplicate field warning, long name and empty fields block creation',
    (t) async {
      await mount(t);
      await createFromActions(t);
      final fields = find.byType(TextField);
      await t.enterText(fields.first, 'School');
      await press(t, find.text('Add Column'));
      await t.enterText(fields.last, 'Name');
      await press(t, find.text('Add Column'));
      await t.enterText(fields.last, 'name');
      await t.settleOrbit();
      await observe(t, 'validation', find.text('Choose a different name'));
      for (final invalid in ['', 'x' * 320]) {
        await t.enterText(fields.last, invalid);
        await t.settleOrbit();
        expect(
          store.withDb(
            pid,
            (d) =>
                d.select("SELECT name FROM sqlite_schema WHERE name='School'"),
          ),
          isEmpty,
        );
      }
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'DRAWER long duplicate list scroll, keyboard search and pinned Settings',
    (t) async {
      for (var i = 0; i < 65; i++) {
        store.chatId = uid();
        store.submit(pid, Statement('SELECT $i'));
      }
      await mount(t);
      await press(t, find.byTooltip('Menu'));
      final settings = find.text('Settings');
      final rect = t.getRect(settings);
      final row = find.text('Query In Arrow');
      expect(row, findsWidgets);
      final start = t.getRect(row.first);
      final list = Scrollable.of(t.element(row.hitTestable().first)).position;
      final origin = list.pixels;
      expect(list.maxScrollExtent, greaterThan(origin));
      await t.timedDrag(
        row.hitTestable().last,
        const Offset(0, -425),
        const Duration(milliseconds: 650),
      );
      await t.settleOrbit();
      expect(list.pixels, greaterThan(origin));
      await t.settleOrbit();
      expect(t.getRect(row.first), isNot(start));
      expect(t.getRect(settings), rect);
      await observe(t, 'scrolling', settings);
      await t.longPress(row.hitTestable().first);
      await t.settleOrbit();
      expect(find.textContaining('Rename'), findsWidgets);
      await t.binding.handlePopRoute();
      await t.settleOrbit();
      await press(t, find.byTooltip('Search Chats'));
      await t.enterText(find.byType(TextField).last, 'no matching chat 99128');
      await t.pump(const Duration(milliseconds: 450));
      await t.settleOrbit();
      expect(find.text('No matching chats.'), findsOneWidget);
      await press(t, find.byTooltip('Close Search'));
      expect(row, findsWidgets);
      expect(t.getRect(settings), rect);
      expect(
        store.cat.select('SELECT COUNT(*) FROM chat').single.values.single,
        65,
      );
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'MAP linked cards, non-drag move, Fit, open and return preserve target',
    (t) async {
      for (final sql in [
        'CREATE TABLE Class(ID INTEGER PRIMARY KEY)',
        'CREATE TABLE School(ID INTEGER PRIMARY KEY,ClassID INTEGER REFERENCES Class(ID))',
      ]) {
        store.apply(store.submit(pid, Statement(sql)) as Review);
      }
      await mount(t);
      await press(t, find.text('Design'));
      final school = find.text('School');
      expect(find.text('Class'), findsWidgets);
      final handle = find.byTooltip('Move School');
      final position = t.getCenter(handle);
      await press(t, handle);
      await press(t, find.byTooltip('Move right'));
      await press(t, find.text('Done'));
      expect(t.getCenter(handle).dx, greaterThan(position.dx));
      await press(t, find.byTooltip('Fit All Tables'));
      await press(t, school);
      await press(t, find.text('Columns · 2'));
      expect(find.text('ClassID'), findsWidgets);
      await press(t, find.byTooltip('Back'));
      expect(handle, findsOneWidget);
      expect(find.byTooltip('Move Class'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'SETTINGS offline license browser lists packages and displays full notice',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showOrbitLicenses(
                  context,
                  load: () async* {
                    yield const OrbitNotice(
                      packages: ['SQLite Core', 'Related library'],
                      text: 'Complete notice ends here',
                      label: 'Public domain',
                    );
                    yield const OrbitNotice(
                      packages: ['Dart SDK'],
                      text: 'Other license',
                    );
                  },
                ),
                child: const Text('Licenses'),
              ),
            ),
          ),
        ),
      );
      await press(t, find.text('Licenses'));
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Dart SDK'), findsOneWidget);
      expect(find.text('Public domain'), findsNWidgets(2));
      await press(t, find.textContaining('SQLite Core'));
      expect(
        find.textContaining('Complete notice ends here', findRichText: true),
        findsWidgets,
      );
      expect(find.text('Also applies to'), findsNothing);
      expect(
        find.textContaining(
          'Also applies to Related library',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('Open'), findsNothing);
      expect(
        find.text('Complete notice ends here', findRichText: true),
        findsOneWidget,
      );
      await press(t, find.byTooltip('Back'));
      expect(find.text('Related library'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
}
