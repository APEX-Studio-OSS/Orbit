import 'support/settle.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:orbit/features/progress/activity.dart';
import 'package:orbit/ui/action_surfaces.dart';
import 'package:orbit/ui/orbit_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/ui/controls.dart';
import 'package:orbit/features/settings/settings.dart';
import 'package:orbit/features/designer/design.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/main.dart';
import 'support/interface.dart';
import 'recovery_widgets_test.dart' show ControlledRepository;

Future<void> capture(WidgetTester t, GlobalKey key, String name) async {
  final dest = Platform.environment['ORBIT_CAPTURE'];
  if (dest == null) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$dest/$name.png').writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  for (final size in [320.0, 390.0, 760.0]) {
    testWidgets('R59 calendar cells, newest labels and selection $size', (
      t,
    ) async {
      final key = GlobalKey();
      for (final day in [
        DateTime(2026, 12, 22),
        DateTime(2026, 12),
        DateTime(2027),
        DateTime(2024, 2, 29),
      ]) {
        final counts = {
          dateKey(DateTime(day.year, day.month, day.day - 1)): 22,
          dateKey(day): 4,
        };
        final stats = ActivitySummary(counts, day);
        expect(
          [stats.total, stats.activeDays, stats.streak, stats.longest],
          [26, 2, 2, 2],
        );
        expect(stats.dayAt(51, day.weekday - 1), day);
        expect(stats.weeks.reduce((x, y) => x + y), 26);
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: size,
                  child: ActivityCard(
                    counts,
                    key: ValueKey(day),
                    clock: () => day,
                  ),
                ),
              ),
            ),
          ),
        );
        await t.settleOrbit();
        final label = const DefaultMaterialLocalizations()
            .formatMonthYear(day)
            .substring(0, 3);
        final newest = find.text(label);
        expect(newest, findsWidgets);
        final rect = t.getRect(newest.last);
        expect(rect.right, lessThanOrEqualTo(size));
        expect(find.textContaining('4 attempts'), findsOneWidget);
        expect(find.text('26'), findsOneWidget);
        expect(find.text('2'), findsNWidgets(3));
        if (day.day == 22) await capture(t, key, 'calendar-${size.toInt()}');
        await t.tap(find.text('Weekly'));
        await t.settleOrbit();
        expect(find.text(stats.describe(day, true)), findsOneWidget);
        final list = find.byType(SingleChildScrollView);
        if (size < 700) {
          await t.drag(list, const Offset(210, 0));
          await t.settleOrbit();
          expect(
            t
                .state<ScrollableState>(
                  find.descendant(of: list, matching: find.byType(Scrollable)),
                )
                .position
                .pixels,
            greaterThan(0),
          );
        }
        await t.tap(find.text('Daily'));
        await t.settleOrbit();
        expect(find.textContaining('4 attempts'), findsOneWidget);
      }
      await t.pumpWidget(const SizedBox());
    });
  }
  for (final dark in [false, true]) {
    testWidgets(
      'R59 destructive sheet tint, single inset and cancellation dark=$dark',
      (t) async {
        final key = GlobalKey();
        int calls = 0;
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              theme: theme(dark ? Brightness.dark : Brightness.light),
              home: Scaffold(
                body: MediaQuery(
                  data: const MediaQueryData(
                    padding: EdgeInsets.only(bottom: 40),
                  ),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Builder(
                      builder: (c) => OrbitSheetFrame(
                        title: 'Animations',
                        body: orbitActions(c, const [
                          OrbitChoice(
                            'remove',
                            'Delete Permanently',
                            OrbitGlyph.trash,
                            danger: true,
                          ),
                        ], choose: (_) => calls++),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.settleOrbit();
        final label = find.text('Delete Permanently');
        final rect = t.getRect(
          find.ancestor(of: label, matching: find.byType(InkWell)).first,
        );
        expect(600 - rect.bottom, inInclusiveRange(52, 56));
        final touch = await t.startGesture(rect.center);
        await t.pump();
        await t.pump(const Duration(milliseconds: 110));
        await capture(t, key, 'delete-held-$dark');
        await touch.cancel();
        await t.settleOrbit();
        expect(calls, 0);
        await t.tap(label);
        await t.settleOrbit();
        expect(calls, 1);
      },
    );
  }

  testWidgets(
    'R59 About keeps text and trailing glyph fixed throughout pressure',
    (t) async {
      final key = GlobalKey();
      final requests = <String>[];
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: theme(Brightness.light),
            home: Scaffold(
              body: AboutSection(
                info: Future.value({'version': '0.9.9'}),
                launch: (key) async {
                  requests.add(key);
                },
              ),
            ),
          ),
        ),
      );
      await t.settleOrbit();
      for (final title in [
        'Privacy Policy',
        'Help & Support',
        'Terms & Conditions',
        'Licenses',
      ]) {
        final row = find.text(title);
        final icon = find.byWidget(
          t
              .widget<ListTile>(
                find.ancestor(of: row, matching: find.byType(ListTile)),
              )
              .trailing!,
        );
        final start = t.getTopLeft(row);
        final arrow = t.getCenter(icon);
        if (title == 'Privacy Policy') await capture(t, key, 'settings-rest');
        for (var i = 0; i < 10; i++) {
          final touch = await t.startGesture(t.getCenter(row));
          await t.pump();
          await t.pump(const Duration(milliseconds: 110));
          if ([0, 1, 9].contains(i)) {
            await capture(t, key, 'setting-${title.split(' ').first}-$i');
          }
          expect(t.getTopLeft(row), start);
          expect(t.getCenter(icon), arrow);
          await touch.moveBy(const Offset(0, 100));
          await touch.up();
          await t.settleOrbit();
          expect(requests, isEmpty);
        }
      }
      await t.tap(find.text('Privacy Policy'));
      await t.settleOrbit();
      expect(requests, ['privacy']);
    },
  );
  testWidgets('R60 real grip, four targets, hold and Done', (t) async {
    final dir = Directory.systemTemp.createTempSync('orbit-v8-');
    final repo = ControlledRepository(dir.path);
    final db = Store(dir.path);
    addTearDown(() {
      db.close();
      dir.deleteSync(recursive: true);
    });
    final pid = db.create('Arrow');
    for (final sql in [
      'CREATE TABLE Student(id INTEGER PRIMARY KEY)',
      'CREATE TABLE Teachers(id INTEGER PRIMARY KEY, student INTEGER REFERENCES Student(id))',
    ]) {
      db.apply(db.submit(pid, Statement(sql)) as Review);
    }
    await t.pumpWidget(Orbit(repo));
    await t.settleOrbit();
    await revealControl(t, find.text('Design'));
    final state = t.state<DesignerState>(find.byType(Designer));
    final other = List.of(state.positions['Student']);
    final x = state.positions['Teachers'][0];
    await revealControl(t, find.byTooltip('Move Teachers'));
    expect(find.text('Done'), findsOneWidget);
    expect(find.byTooltip('Zoom In'), findsNothing);
    final arrow = find.byTooltip('Move right');
    final hold = await t.startGesture(t.getCenter(arrow));
    await t.pump(const Duration(milliseconds: 349));
    expect(state.positions['Teachers'][0], x);
    for (final ms in [1, 110, 110, 110]) {
      await t.pump(Duration(milliseconds: ms));
    }
    expect(state.positions['Teachers'][0], x + 128);
    await hold.up();
    await t.settleOrbit();
    for (final name in ['left', 'up', 'down', 'right']) {
      final before = List.of(state.positions['Teachers']);
      final a = find.byTooltip('Move $name');
      expect(t.getSize(a).shortestSide, greaterThanOrEqualTo(48));
      final tap = await t.startGesture(t.getCenter(a));
      await t.pump(const Duration(milliseconds: 349));
      await tap.up();
      await t.pump();
      final delta = switch (name) {
        'left' => const Offset(-32, 0),
        'right' => const Offset(32, 0),
        'up' => const Offset(0, -32),
        _ => const Offset(0, 32),
      };
      expect(state.positions['Teachers'], [
        before[0] + delta.dx,
        before[1] + delta.dy,
      ]);
    }
    final aborted = await t.startGesture(t.getCenter(arrow));
    await t.pump(const Duration(milliseconds: 250));
    await aborted.moveBy(const Offset(50, 0));
    await aborted.up();
    await t.pump(const Duration(seconds: 1));
    expect(state.positions['Teachers'][0], x + 128);
    final first = await t.startGesture(t.getCenter(arrow));
    await t.pump();
    final second = await t.startGesture(
      t.getCenter(find.byTooltip('Move left')),
    );
    await t.pump(const Duration(seconds: 1));
    await second.up();
    await first.up();
    await t.settleOrbit();
    expect(state.positions['Teachers'][0], x + 128);

    await revealControl(t, find.text('Done'));
    await t.pump(const Duration(seconds: 1));
    expect(state.positions['Teachers'][0], x + 128);
    expect(state.positions['Student'], other);
    expect(find.byTooltip('Zoom In'), findsOneWidget);
  });
}
