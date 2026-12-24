import 'package:flutter/gestures.dart' show PointerScrollEvent;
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
  for (final (w, h, scale, rtl, still) in [
    (400, 820, 1.0, false, false),
    (480, 850, 1.0, true, true),
  ]) {
    testWidgets(
      'R60 grip drag, pan, resize, focus, scroll, cancellation and four bounds $w x $h scale=$scale rtl=$rtl reduced=$still',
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
        expect(before.isEmpty, isFalse);
        final zoom = state.camera.value.clone();
        final other = List.of(state.positions['Student']);
        double x() => state.positions['Teachers'][0].toDouble();
        final grip = find.byTooltip('Move Teachers');
        final anchor = List.of(state.positions['Teachers']);
        await t.timedDrag(
          grip,
          const Offset(54, 42),
          const Duration(milliseconds: 370),
        );
        await t.settleOrbit();
        expect(state.positions['Teachers'], isNot(equals(anchor)));
        final moved = List.of(state.positions['Teachers']);
        await t.timedDrag(
          find.byType(InteractiveViewer),
          const Offset(-62, -20),
          const Duration(milliseconds: 360),
        );
        await t.settleOrbit();
        expect(state.camera.value, isNot(equals(zoom)));
        expect(state.positions['Teachers'], moved);
        await revealControl(t, find.byTooltip('Fit All Tables'));
        await revealControl(t, grip);
        final right = find.byTooltip('Move right');
        for (final mode in [
          'cancel',
          'focus',
          'scroll',
          'resize',
          'second',
          'stop',
        ]) {
          final here = x();
          final g = await t.startGesture(t.getCenter(right));
          await t.pump();
          await t.pump(const Duration(milliseconds: 352));
          expect(x(), here + 32);
          if (mode == 'cancel') {
            await g.cancel();
          }
          if (mode == 'focus') {
            FocusManager.instance.primaryFocus!.unfocus();
            await t.pump();
          }
          if (mode == 'scroll') {
            await t.sendEventToBinding(
              PointerScrollEvent(
                position: t.getCenter(right),
                scrollDelta: const Offset(0, 10),
              ),
            );
            await t.pump();
          }
          if (mode == 'resize') {
            t.view.physicalSize = Size(w.toDouble() + 50, h.toDouble());
            await t.pump();
          }
          if (mode == 'second') {
            final second = await t.startGesture(
              t.getCenter(find.byTooltip('Move left')),
            );
            await t.pump();
            await second.up();
          }
          if (mode == 'stop') {
            await t.tap(find.text('Done'));
            await t.pump();
          }
          await t.pump(const Duration(milliseconds: 1450));
          if (mode != 'cancel') await g.up();
          await t.settleOrbit();
          expect(x(), here + 32, reason: mode);
          if (mode == 'stop') {
            expect(right, findsNothing);
            await revealControl(t, find.byTooltip('Fit All Tables'));
            await revealControl(t, grip);
          }
        }
        for (final (dir, axis, near, goal) in [
          ('right', 0, 47990.0, 48000.0),
          ('down', 1, 129999.0, 130000.0),
          ('left', 0, 32.0, 30.0),
          ('up', 1, 14.0, 12.0),
        ]) {
          state.positions['Teachers'] = [
            axis == 0 ? near : x(),
            axis == 1 ? near : 300.0,
          ];
          final f = find.byTooltip('Move $dir');
          final g = await t.startGesture(t.getCenter(f));
          await t.pump();
          await t.pump(const Duration(milliseconds: 351));
          final accepted = state.positions['Teachers'];
          expect(accepted[axis], goal);
          for (final dt in [110, 210, 450, 1200]) {
            await t.pump(Duration(milliseconds: dt));
            expect(identical(state.positions['Teachers'], accepted), isTrue);
          }
          await g.up();
          await t.settleOrbit();
          expect(state.positions['Teachers'][axis], goal);
        }
        await t.tap(find.text('Done'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 35));
        await t.pump(const Duration(seconds: 2));
        expect(state.positions['Student'], other);
        expect(repo.submits, 0);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
