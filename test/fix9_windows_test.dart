import 'support/settle.dart';
import 'support/interface.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/main.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/features/designer/sheet_viewport.dart';
import 'workspace_test.dart' show Local;

const sizes = [
  Size(320, 568),
  Size(360, 740),
  Size(393, 852),
  Size(412, 915),
  Size(740, 360),
  Size(600, 960),
  Size(800, 1280),
  Size(840, 640),
  Size(1024, 768),
  Size(1280, 800),
  Size(1366, 768),
  Size(1600, 900),
  Size(540, 480),
];
const densities = <double>[1, 1.5, 2, 2.625, 3];
final capture = Platform.environment['ORBIT_CAPTURE'];

Future<void> fonts() async {
  if (!Platform.isWindows) return;
  final sdk = Platform.environment['FLUTTER_ROOT'];
  if (sdk != null) {
    final icons = File(
      '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (await icons.exists()) {
      final loader = FontLoader('MaterialIcons')
        ..addFont(icons.readAsBytes().then(ByteData.sublistView));
      await loader.load();
    }
  }
  for (final pair in {
    'sans-serif': 'arial',
    'Roboto': 'arial',
    'monospace': 'consola',
  }.entries) {
    final file = File('C:/Windows/Fonts/${pair.value}.ttf');
    if (await file.exists()) {
      final loader = FontLoader(pair.key)
        ..addFont(file.readAsBytes().then(ByteData.sublistView));
      if (pair.value == 'arial') {
        loader.addFont(
          File(
            'C:/Windows/Fonts/arialbd.ttf',
          ).readAsBytes().then(ByteData.sublistView),
        );
      }
      await loader.load();
    }
  }
}

Local prepare() {
  final dir = Directory.systemTemp.createTempSync('orbit-geometry');
  addTearDown(() => dir.deleteSync(recursive: true));
  final db = Store(dir.path);
  final pid = db.create('Arrow');
  for (final sql in [
    'CREATE TABLE School(ID INTEGER PRIMARY KEY, Name TEXT, Roll INTEGER, Grade TEXT)',
    "INSERT INTO School VALUES (1,'Ash',17,'A')",
    "INSERT INTO School VALUES(2,'Jo',6,'B')",
  ]) {
    db.apply(db.submit(pid, Statement(sql)) as Review);
  }
  db.close();
  return Local(dir.path);
}

Future<void> press(WidgetTester t, Finder f) async {
  expect(f, findsWidgets);
  await t.ensureVisible(f.first);
  await t.settleOrbit();
  expect(
    f.hitTestable(),
    findsWidgets,
    reason: 'The revealed control must accept a pointer event',
  );
  await t.tap(f.hitTestable().first, kind: ui.PointerDeviceKind.mouse);
  await t.settleOrbit();
}

void main() {
  setUpAll(fonts);
  for (final (index, size) in sizes.indexed) {
    for (final dark in [false, true]) {
      final name =
          '${size.width.toInt()}x${size.height.toInt()}-${dark ? "dark" : "light"}';
      testWidgets('WINDOW seven mounted surfaces $name', (t) async {
        final repo = prepare(), key = GlobalKey();
        final density = densities[index % densities.length];
        t.view.devicePixelRatio = density;
        t.view.physicalSize = size * density;
        t.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
        Future<void> mount() async {
          await t.pumpWidget(const SizedBox());
          await t.pumpWidget(RepaintBoundary(key: key, child: Orbit(repo)));
          await t.settleOrbit();
        }

        Future<void> record(String state, Finder anchor) async {
          expect(t.takeException(), isNull);
          expect(anchor.hitTestable(), findsWidgets, reason: state);
          final r = t.getRect(anchor.hitTestable().first);
          expect((Offset.zero & size).contains(r.center), isTrue);
          expect(r.isEmpty, isFalse);
          final row = {
            'window': name,
            'dpr': density,
            'state': state,
            'anchor': [r.left, r.top, r.width, r.height],
          };
          debugPrint('ORBIT_WINDOW ${jsonEncode(row)}');
          if (capture == null) return;
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          await t.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: density);
            try {
              final png = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(
                '$capture/$name-$state.png',
              ).writeAsBytes(png!.buffer.asUint8List());
            } finally {
              image.dispose();
            }
          });
        }

        await mount();
        final run = find.byTooltip('Run');
        expect(t.getSize(run).shortestSide, greaterThanOrEqualTo(48));
        expect(
          Theme.of(t.element(run)).brightness,
          dark ? Brightness.dark : Brightness.light,
        );
        await record('sql', run);
        if (size.width < 840 || size.height < 410) {
          await press(t, find.byTooltip('Menu'));
        }
        await record('drawer', find.text('Databases'));
        await press(t, find.byTooltip('Search Chats'));
        expect(find.byTooltip('Close Search'), findsOneWidget);
        await press(t, find.byTooltip('Close Search'));
        await press(t, find.text('Settings'));
        await record('settings', find.byTooltip('Back'));
        await mount();
        await createFromActions(t);
        await t.enterText(find.byType(TextField).first, 'Lessons');
        await t.settleOrbit();
        await press(t, find.text('Add Column'));
        await t.enterText(find.byType(TextField).last, 'Title');
        await t.settleOrbit();
        final rules = find.byTooltip('Options For Title');
        await t.ensureVisible(rules);
        await t.settleOrbit();
        await record('form', rules);
        await press(t, rules);
        await t.ensureVisible(find.text('Required'));
        await t.settleOrbit();
        await record('rules', find.text('Required'));
        await mount();
        await press(t, find.text('Design'));
        await record('map', find.byTooltip('Fit All Tables'));
        await press(t, find.text('School'));
        await press(t, find.byTooltip('Compare Rows'));
        expect(find.byType(SheetViewport), findsOneWidget);
        await record('grid', find.text('Jo'));
        await press(t, find.byTooltip('Back'));
        await press(t, find.text('Jo'));
        await press(t, find.text('Jo').last);
        await t.enterText(valueInput, '001');
        await t.settleOrbit();
        await record('editing', valueInput);
        await keyboardStep(t);
        expect(
          find.descendant(
            of: find.byType(ListTile),
            matching: find.text('001'),
          ),
          findsOneWidget,
        );
        final check = Store(repo.root);
        expect(
          check.withDb(
            check.projects().single['id'],
            (db) =>
                db.select('SELECT Name FROM School WHERE ID=2').single['Name'],
          ),
          'Jo',
        );
        check.close();
        await t.pumpWidget(const SizedBox());
      });
    }
  }
  for (final (size, scale) in const [
    (Size(320, 568), 2.0),
    (Size(540, 480), 1.3),
    (Size(1024, 768), 1.5),
  ]) {
    testWidgets(
      'A11Y INPUT high contrast bold reduced motion $size at $scale',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.reset);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        t.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(
              boldText: true,
              highContrast: true,
              disableAnimations: true,
            );
        addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final repo = prepare();
        await t.pumpWidget(Orbit(repo));
        await t.settleOrbit();
        final sql = find.byType(TextField);
        await t.enterText(sql, 'SELECT 738 AS measured');
        final c = t.widget<TextField>(sql).controller!;
        c.value = c.value.copyWith(
          composing: const TextRange(start: 7, end: 10),
        );
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.settleOrbit();
        expect(c.text, 'SELECT 738 AS measured');
        expect(find.text('738'), findsNothing);
        c.clearComposing();
        await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await t.settleOrbit();
        expect(find.text('738'), findsOneWidget);
        await press(t, find.text('Design'));
        await press(t, find.text('School'));
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'WINDOW INPUT editing row two through every breakpoint, composition and IME',
    (t) async {
      final repo = prepare();
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 740);
      addTearDown(t.view.reset);
      await t.pumpWidget(Orbit(repo));
      await t.settleOrbit();
      await press(t, find.text('Design'));
      await press(t, find.text('School'));
      await press(t, find.text('Jo'));
      await press(t, find.text('Jo').last);
      final edit = find.descendant(
        of: valueInput,
        matching: find.byType(EditableText),
      );
      final original = t.state<EditableTextState>(edit);
      const value = TextEditingValue(
        text: 'a001b',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 1, end: 4),
      );
      t.testTextInput.updateEditingValue(value);
      t.view.viewInsets = const FakeViewPadding(bottom: 335);
      await t.settleOrbit();
      final points = [360, 599, 600, 839, 840, 1199, 1200, 1599, 1600];
      for (final width in [...points, ...points.reversed]) {
        t.view.physicalSize = Size(width.toDouble(), 740);
        await t.pump();
        expect(t.takeException(), isNull);
        await t.settleOrbit();
        expect(t.state<EditableTextState>(edit), same(original));
        expect(original.widget.controller.value, value);
        expect(original.widget.focusNode.hasFocus, isTrue);
        final rect = t.getRect(edit);
        expect(rect.bottom, lessThanOrEqualTo(405));
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(find.text('Done'), findsNothing);
        expect(valueInput.hitTestable(), findsOneWidget);
      }
      await t.pumpWidget(const SizedBox());
    },
  );
}
