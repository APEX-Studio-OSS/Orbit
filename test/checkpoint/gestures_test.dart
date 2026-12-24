import 'package:orbit/app/workspace.dart';
import '../support/settle.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/ui/controls.dart';
import 'package:orbit/features/designer/design.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import '../support/interface.dart';
import '../recovery_widgets_test.dart' show ControlledRepository;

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
  for (final scale in [0.65, 1.0, 1.8]) {
    testWidgets(
      'R60 interrupted moves, zoom, self links, boundaries and re-entry $scale',
      (t) async {
        const w = 540, h = 760, rtl = false, still = false;
        t.view.physicalSize = Size(w.toDouble(), h.toDouble());
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final key = GlobalKey();
        final dir = Directory.systemTemp.createTempSync('orbit-v8-');
        final repo = ControlledRepository(dir.path);
        final db = Store(dir.path);
        addTearDown(() {
          db.close();
          dir.deleteSync(recursive: true);
        });
        final pid = db.create('Arrow very long school project name');
        for (final sql in [
          'CREATE TABLE Student(id INTEGER PRIMARY KEY)',
          'CREATE TABLE Teachers(id INTEGER PRIMARY KEY, student INTEGER REFERENCES Student(id),lead INTEGER REFERENCES Teachers(id))',
        ]) {
          db.apply(db.submit(pid, Statement(sql)) as Review);
        }

        await t.pumpWidget(
          MaterialApp(
            home: Workspace(repo),
            theme: theme(Brightness.light),
            builder: (c, child) => RepaintBoundary(
              key: key,
              child: MediaQuery(
                data: MediaQuery.of(c).copyWith(
                  disableAnimations: still,
                  accessibleNavigation: still,
                  highContrast: rtl,
                  textScaler: TextScaler.linear(scale),
                ),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: child!,
                ),
              ),
            ),
          ),
        );
        await t.settleOrbit();
        await revealControl(t, find.text('Design'));
        final state = t.state<DesignerState>(find.byType(Designer));

        final grip = find.byTooltip('Move Teachers');
        final right = find.byTooltip('Move right');
        final plus = find.byTooltip('Zoom In');
        final picker = find.byKey(const ValueKey('current-database'));
        Future<void> fit() async {
          await revealControl(t, find.byTooltip('Fit All Tables'));
        }

        await fit();
        await revealControl(t, scale < 1 ? find.byTooltip('Zoom Out') : plus);
        final before = state.camera.value.clone();
        final other = List.of(state.positions['Student']);
        final initial = state.positions['Teachers'][0];
        final anchor = t.getRect(picker);
        await t.tap(grip);
        await t.pump();
        await t.pump(const Duration(milliseconds: 106));
        expect(right, findsOneWidget);
        expect(plus, findsNothing);
        expect(t.getRect(picker), anchor);
        await capture(t, key, 'opening-$scale');
        await t.tap(find.text('Done'));
        await t.pump();
        expect(right, findsNothing);
        expect(plus, findsOneWidget);
        await t.pump(const Duration(milliseconds: 38));
        await t.tap(grip);
        await t.settleOrbit();
        expect(plus, findsNothing);
        expect(right.hitTestable(), findsOneWidget);
        expect(t.getRect(picker), anchor);
        for (int i = 0; i < 10; i++) {
          await t.tap(right);
          await t.pump(const Duration(milliseconds: 25));
          expect(state.positions['Teachers'][0], initial + 32);
          if ([0, 1, 9].contains(i)) await capture(t, key, 'moving-$scale-$i');
          await t.tap(find.byTooltip('Move left'));
          await t.pump(const Duration(milliseconds: 25));
          expect(state.positions['Teachers'][0], initial);
        }
        await t.settleOrbit();
        expect(state.camera.value, before);
        expect(state.positions['Student'], other);
        final bound = await t.startGesture(t.getCenter(right));
        await t.pump(const Duration(milliseconds: 354));
        expect(state.positions['Teachers'][0], initial + 32);
        await t.binding.handlePopRoute();
        await t.settleOrbit();
        await bound.up();
        await t.pump(const Duration(seconds: 2));
        expect(state.positions['Teachers'][0], initial + 32);
        expect(plus, findsOneWidget);
        await fit();
        await revealControl(t, grip);
        final a = await t.startGesture(t.getCenter(right));
        await t.pump(const Duration(milliseconds: 354));
        await t.tap(find.text('SQL'));
        await t.settleOrbit();
        await a.up();
        await t.pump(const Duration(seconds: 2));
        expect(right, findsNothing);
        expect(find.byTooltip('Run'), findsOneWidget);
        await revealControl(t, find.text('Design'));
        final reopened = t.state<DesignerState>(find.byType(Designer));
        expect(reopened.positions['Teachers'][0], initial + 64);
        expect(reopened.positions['Student'], other);
        await fit();
        final prev = List.of(reopened.positions['Teachers']);
        final pan = await t.startGesture(t.getCenter(grip));
        for (int i = 0; i < 8; i++) {
          await pan.moveBy(const Offset(-9, 8));
          await t.pump(const Duration(milliseconds: 30));
        }
        await pan.up();
        await t.settleOrbit();
        expect(reopened.positions['Teachers'], isNot(equals(prev)));
        final moved = List.of(reopened.positions['Teachers']);
        final canvas = find.byType(InteractiveViewer);
        final center = t.getCenter(canvas);
        final cam = reopened.camera.value.clone();
        final g1 = await t.startGesture(center - const Offset(30, 0));
        final g2 = await t.startGesture(center + const Offset(30, 0));
        for (int i = 0; i < 5; i++) {
          await g1.moveBy(const Offset(-9, 0));
          await g2.moveBy(const Offset(9, 0));
          await t.pump(const Duration(milliseconds: 30));
        }
        await g1.up();
        await g2.up();
        await t.settleOrbit();
        expect(reopened.camera.value, isNot(equals(cam)));
        expect(reopened.positions['Teachers'], moved);
        expect(repo.submits, 0);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
