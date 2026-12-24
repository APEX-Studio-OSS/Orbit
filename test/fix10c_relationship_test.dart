import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/features/designer/design.dart';
import 'package:orbit/features/designer/relationship_layer.dart';
import 'package:orbit/main.dart';

import 'checkpoint/limits_test.dart' show capture;
import 'fix9_windows_test.dart' show fonts;
import 'support/interface.dart';
import 'support/settle.dart';
import 'workspace_test.dart' show Local;

const _label = 'Teachers.SchoolID references School.ID';

void main() {
  setUpAll(fonts);
  test('Unclipped handles stay on visible spans at all four edges', () {
    const viewport = Rect.fromLTWH(0, 0, 300, 300);
    const center = Offset(150, 150);
    for (final edge in const [
      Offset(-10, 150),
      Offset(310, 150),
      Offset(150, -10),
      Offset(150, 310),
    ]) {
      final obstacle = Rect.fromCenter(center: center, width: 56, height: 56);
      final handle = visibleRelationshipHandle(
        points: [center, edge],
        preferred: edge,
        viewport: viewport,
        obstacles: [obstacle],
      );
      expect(viewport.deflate(24).contains(handle), isTrue);
      expect(obstacle.inflate(24).contains(handle), isFalse);
      expect(
        (handle - center).distance + (edge - handle).distance,
        (edge - center).distance,
      );
      expect(
        visibleRelationshipHandle(
          points: [edge, edge + (edge - center)],
          preferred: edge,
          viewport: viewport,
          obstacles: [],
        ),
        edge,
      );
    }
  });
  for (final width in [412.0, 600.0]) {
    testWidgets('C09 Arrow movement, Done, return, hold, Fit and pan $width', (
      t,
    ) async {
      final dir = Directory.systemTemp.createTempSync('orbit-link-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final db = Store(dir.path);
      final id = db.create('Arrow');
      for (final sql in [
        'CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT,Roll INTEGER,Grade TEXT)',
        'INSERT INTO School VALUES(1,101,41,8)',
        'CREATE TABLE Teachers(ID INTEGER PRIMARY KEY,SchoolID INTEGER REFERENCES School(ID))',
      ]) {
        db.apply(db.submit(id, Statement(sql)) as Review);
      }
      db.close();
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 915);
      addTearDown(t.view.reset);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(key: key, child: Orbit(Local(dir.path))),
      );
      await t.settleOrbit();
      await revealControl(t, find.text('Design'));
      DesignerState scene() => t.state<DesignerState>(find.byType(Designer));
      List<Offset> path() => t
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.painter)
          .whereType<RelationshipLayer>()
          .single
          .wires
          .single
          .points;
      final control = find.byTooltip(_label);
      final viewer = find.byType(InteractiveViewer);
      final school = List.of(scene().positions['School']);
      final start = scene().camera.value.clone();
      Future<void> check(String step) async {
        final state = scene();
        final view =
            (state.viewportOrigin + t.getTopLeft(viewer)) & state.viewport;
        final target = t.getRect(control);
        final button = find.descendant(
          of: control,
          matching: find.byType(InkWell),
        );
        final data = t.getSemantics(button).getSemanticsData();
        final edge = view.inflate(.01);
        debugPrint(
          'LINK $width $step zoom=${state.zoom} view=$view target=$target tap=${button.hitTestable().evaluate().length} action=${data.hasAction(ui.SemanticsAction.tap)}',
        );
        await capture(t, key, 'link-${width.toInt()}-$step');
        expect(
          edge.contains(target.topLeft) && edge.contains(target.bottomRight),
          isTrue,
          reason: step,
        );
        expect(button.hitTestable(), findsOneWidget);
        expect(data.flagsCollection.isButton, isTrue);
        expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
        expect(data.tooltip, _label);
        expect(state.positions['School'], school);
        final points = path();
        final mid = state.camera.toScene(target.center - t.getTopLeft(viewer));
        expect(
          [
            for (int n = 1; n < points.length; n++)
              Rect.fromPoints(points[n - 1], points[n]).inflate(.02),
          ].any((r) => r.contains(mid)),
          isTrue,
        );
      }

      await check('before');
      await revealControl(t, find.byTooltip('Move Teachers'));
      final arrow = find.byTooltip('Move right');
      await revealControl(t, arrow);
      expect(scene().camera.value, start);
      expect(scene().positions['Teachers'][0], 138);
      await check('release');
      await revealControl(t, find.text('Done'));
      await check('done');
      await t.tap(control);
      await t.settleOrbit();
      expect(find.text('Edit Link'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.settleOrbit();
      await revealControl(t, find.text('SQL'));
      await revealControl(t, find.text('Design'));
      await check('return');
      await revealControl(t, find.byTooltip('Fit All Tables'));
      await check('fit');
      await revealControl(t, find.byTooltip('Move Teachers'));
      final hold = await t.startGesture(t.getCenter(arrow));
      await t.pump(const Duration(milliseconds: 351));
      await t.pump(const Duration(milliseconds: 101));
      await check('held');
      final x = scene().positions['Teachers'][0];
      await hold.up();
      await t.settleOrbit();
      expect(scene().positions['Teachers'][0], x);
      await check('stopped');
      await revealControl(t, find.text('Done'));
      await revealControl(t, find.byTooltip('Fit All Tables'));
      await check('refit');
      final teacher = List.of(scene().positions['Teachers']);
      for (final zoom in [.72, 1.0]) {
        final state = scene();
        final points = path();
        final lane = (points[1] + points[points.length - 2]) / 2;
        final view = state.viewportOrigin & state.viewport;
        for (final edge in ['right', 'top', 'bottom', 'left']) {
          final placement = switch (edge) {
            'right' => Offset(view.right - 6, view.center.dy),
            'left' => Offset(view.left + 6, view.center.dy),
            'top' => Offset(view.center.dx, view.top + 6),
            _ => Offset(view.center.dx, view.bottom - 6),
          };
          final offset = placement - lane * zoom;
          final matrix = Matrix4.identity()
            ..translateByDouble(offset.dx, offset.dy, 0, 1)
            ..scaleByDouble(zoom, zoom, zoom, 1);
          state.camera.value = matrix;
          await t.settleOrbit();
          if (edge == 'left') {
            // Both cards were deliberately panned off the left edge.
            expect(find.byTooltip('Move Teachers').hitTestable(), findsNothing);
          } else {
            await check('$edge-$zoom');
          }
          expect(state.camera.value, matrix);
          expect(state.positions['Teachers'], teacher);
        }
        await revealControl(t, find.byTooltip('Fit All Tables'));
      }
      await t.pumpWidget(const SizedBox());
      await t.settleOrbit();
    });
  }
}
