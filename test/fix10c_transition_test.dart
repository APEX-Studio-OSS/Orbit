import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/workspace.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/ui/controls.dart';

import 'checkpoint/limits_test.dart' show capture;
import 'fix9_windows_test.dart' show fonts;
import 'support/interface.dart';
import 'support/settle.dart';
import 'workspace_test.dart' show Local;

void main() {
  setUpAll(fonts);
  for (final dark in [false, true]) {
    testWidgets(
      'C13 live crossfade exclusivity, reversal and repeat sheets dark=$dark',
      (t) async {
        final dir = Directory.systemTemp.createTempSync('orbit-fades-');
        addTearDown(() => dir.deleteSync(recursive: true));
        Store(dir.path)
          ..create('Arrow')
          ..close();
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(412, 915);
        addTearDown(t.view.reset);
        final key = GlobalKey();
        await t.pumpWidget(
          MaterialApp(
            theme: theme(dark ? Brightness.dark : Brightness.light),
            home: Workspace(Local(dir.path)),
            builder: (c, child) => RepaintBoundary(key: key, child: child),
          ),
        );
        await t.settleOrbit();
        final field = find.byType(TextField).hitTestable().last;
        await t.enterText(field, 'USE Arrow;');
        await t.settleOrbit();
        final controller = t.widget<TextField>(field).controller!;
        final zoom = find.byTooltip('Zoom In');
        final stamp = t.getCenter(find.byTooltip('Menu'));
        double alpha() => t
            .widget<Opacity>(
              find
                  .descendant(
                    of: find.byKey(const ValueKey('canvas-layer')),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity;
        void check(int n) {
          expect(t.getCenter(find.byTooltip('Menu')), stamp);
          expect(find.byTooltip('New Chat'), findsOneWidget);
          final editor = find.byType(EditableText).hitTestable();
          expect(
            editor.evaluate().length + zoom.hitTestable().evaluate().length,
            lessThanOrEqualTo(1),
          );
          final buttons = [
            'Run',
            'New Table',
            'Zoom In',
          ].map((s) => find.bySemanticsLabel(s).evaluate().length).toList();
          expect(buttons.every((count) => count <= 1), isTrue);
          expect(buttons.first > 0 && (buttons[1] + buttons.last) > 0, isFalse);
          if (alpha() > .10 && alpha() < .90) {
            expect(zoom.hitTestable(), findsNothing);
            expect(editor, findsNothing);
          }
          debugPrint(
            'FADE $dark $n ${alpha()} ${editor.evaluate().length} ${zoom.hitTestable().evaluate().length} semantics=$buttons',
          );
        }

        for (var use = 1; use <= 30; use++) {
          if (use == 11) {
            for (final s in [
              AppLifecycleState.inactive,
              AppLifecycleState.hidden,
              AppLifecycleState.paused,
              AppLifecycleState.hidden,
              AppLifecycleState.inactive,
              AppLifecycleState.resumed,
            ]) {
              t.binding.handleAppLifecycleStateChanged(s);
              await t.pump();
            }
          }
          await t.tap(find.text('Design'));
          await t.pump();
          final sample = [1, 2, 10, 11, 30].contains(use);
          if (sample) {
            await t.pump(const Duration(milliseconds: 55));
            check(use);
            final a = alpha();
            expect(a, inExclusiveRange(0.0, 1.0));
            await t.pump(const Duration(milliseconds: 40));
            check(use);
            expect(alpha(), greaterThan(a));
            await t.pump(const Duration(milliseconds: 54));
            check(use);
            expect(alpha(), inExclusiveRange(.15, .90));
            await capture(t, key, 'crossfade-$dark-$use');
            final later = alpha();
            await t.tap(find.text('SQL'));
            await t.pump();
            await t.pump(const Duration(milliseconds: 65));
            check(use);
            expect(alpha(), lessThan(later));
            await t.tap(find.text('Design'));
          }
          await t.settleOrbit();
          expect(zoom.hitTestable(), findsOneWidget);
          expect(find.byType(EditableText).hitTestable(), findsNothing);
          if (sample) {
            for (final (name, target) in [
              ('zoom', zoom),
              ('new-table', find.text('New Table')),
            ]) {
              final rect = t.getRect(target);
              debugPrint('PRESS $dark $use $name $rect');
              await capture(t, key, '$name-$dark-$use-before');
              final hold = await t.startGesture(rect.center);
              await t.pump();
              await t.pump(const Duration(milliseconds: 156));
              await capture(t, key, '$name-$dark-$use-held');
              expect(t.getRect(target), rect);
              await hold.cancel();
              await t.settleOrbit();
              await capture(t, key, '$name-$dark-$use-cancel');
              expect(t.getRect(target), rect);
            }
          }
          await openDatabases(t);
          await t.tap(find.byTooltip('Manage Arrow'));
          await t.pump();
          await t.pump(const Duration(milliseconds: 70));
          final sheet = find.byType(BottomSheet);
          final y = t.getTopLeft(sheet).dy;
          await t.settleOrbit();
          expect(t.getTopLeft(sheet).dy, lessThan(y));
          if (sample) {
            final target = find.text('Rename');
            final rect = t.getRect(target);
            debugPrint('PRESS $dark $use rename $rect');
            await capture(t, key, 'rename-$dark-$use-before');
            final hold = await t.startGesture(rect.center);
            await t.pump();
            await t.pump(const Duration(milliseconds: 156));
            await capture(t, key, 'rename-$dark-$use-held');
            await hold.cancel();
            await t.settleOrbit();
            await capture(t, key, 'rename-$dark-$use-cancel');
            expect(t.getRect(target), rect);
            expect(find.text('Rename Database'), findsNothing);
          }
          await t.binding.handlePopRoute();
          await t.settleOrbit();
          await revealControl(t, find.byTooltip('Back'));
          await revealControl(t, find.text('SQL'));
          expect(zoom.hitTestable(), findsNothing);
          expect(t.widget<TextField>(field).controller, same(controller));
          expect(controller.text, 'USE Arrow;');
          final data = t
              .getSemantics(find.bySemanticsLabel('Run'))
              .getSemanticsData();
          expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
          expect(t.takeException(), isNull);
        }
        await t.pumpWidget(const SizedBox());
        await t.settleOrbit();
      },
    );
  }
}
