import 'package:orbit/app/workspace.dart';
import 'package:flutter/services.dart';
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
  for (final (w, h, scale, rtl, still) in [
    (320, 610, 2.0, true, true),
    (360, 740, 1.0, false, false),
    (390, 844, 1.5, false, false),
    (412, 914, 1.0, false, false),
    (740, 320, 2.0, true, false),
    (1280, 810, 1.2, false, false),
    (480, 410, 1.5, false, true),
  ]) {
    testWidgets(
      'R60 directional targets, semantic and keyboard control, bounds, cancel $w x $h scale=$scale rtl=$rtl reduced=$still',
      (t) async {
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
          'CREATE TABLE Teachers(id INTEGER PRIMARY KEY, student INTEGER REFERENCES Student(id))',
        ]) {
          db.apply(db.submit(pid, Statement(sql)) as Review);
        }

        await t.pumpWidget(
          MaterialApp(
            home: Workspace(repo),
            theme: theme(rtl ? Brightness.dark : Brightness.light),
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
                  textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                  child: child!,
                ),
              ),
            ),
          ),
        );
        await t.settleOrbit();
        await revealControl(t, find.text('Design'));
        final state = t.state<DesignerState>(find.byType(Designer));
        final picker = find.byKey(const ValueKey('current-database'));
        final before = t.getRect(picker);
        final zoom = state.camera.value.clone();
        final other = List.of(state.positions['Student']);
        double x() => state.positions['Teachers'][0].toDouble();
        final origin = x();
        await revealControl(t, find.byTooltip('Move Teachers'));
        expect(find.text('Done').hitTestable(), findsOneWidget);
        expect(find.text('New Table'), findsNothing);
        expect(t.getRect(picker), before);
        expect(state.camera.value, zoom);
        await capture(t, key, 'dock-$w');
        final r = find.byTooltip('Move right');
        var last = -1.0;
        for (final name in ['left', 'right', 'up', 'down']) {
          final a = find.byTooltip('Move $name');
          final rect = t.getRect(a);
          expect(rect.shortestSide, greaterThanOrEqualTo(48));
          expect(rect.left, greaterThanOrEqualTo(last));
          expect(rect.right, lessThanOrEqualTo(w));
          expect(rect.bottom, lessThanOrEqualTo(h));
          last = rect.right;
          expect(a.hitTestable(), findsOneWidget);
          expect(find.bySemanticsLabel('Move $name'), findsOneWidget);
        }
        await t.tap(r);
        await t.pump();
        expect(x(), origin + 32);
        await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await t.pump();
        expect(x(), origin);
        final node = t.getSemantics(find.bySemanticsLabel('Move right'));
        expect(
          node.getSemanticsData().hasAction(ui.SemanticsAction.tap),
          isTrue,
        );
        node.owner!.performAction(node.id, ui.SemanticsAction.tap);
        await t.pump();
        expect(x(), origin + 32);
        final touching = await t.startGesture(t.getCenter(r));
        await t.pump(const Duration(milliseconds: 350));
        expect(x(), origin + 64);
        await touching.moveBy(const Offset(64, 0));
        await t.pump(const Duration(seconds: 2));
        await touching.up();
        await t.pump();
        expect(x(), origin + 64);
        final exiting = await t.startGesture(t.getCenter(r));
        await t.pump(const Duration(milliseconds: 350));
        expect(x(), origin + 96);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump(const Duration(seconds: 2));
        await exiting.cancel();
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.settleOrbit();
        expect(x(), origin + 96);
        expect(r, findsNothing);
        await revealControl(t, find.byTooltip('Fit All Tables'));
        await revealControl(t, find.byTooltip('Move Teachers'));
        final left = find.byTooltip('Move left');
        final bound = await t.startGesture(t.getCenter(left));
        for (int i = 0; i < 26; i++) {
          await t.pump(const Duration(milliseconds: 115));
        }
        await bound.up();
        await t.settleOrbit();
        expect(x(), 30);
        await t.pump(const Duration(seconds: 2));
        expect(x(), 30);
        expect(state.positions['Student'], other);
        await revealControl(t, find.text('Done'));
        expect(find.text('New Table'), findsOneWidget);
        expect(r, findsNothing);
        expect(repo.submits, 0);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
