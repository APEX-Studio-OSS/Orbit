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
  for (final dark in [false, true]) {
    for (final area in ['about', 'editor', 'design', 'databases', 'row']) {
      testWidgets('R59.12 live $area cancel, release and geometry dark=$dark', (
        t,
      ) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(412, 892);
        addTearDown(t.view.reset);
        final dir = Directory.systemTemp.createTempSync('orbit-mask-');
        final db = Store(dir.path);
        addTearDown(() {
          db.close();
          dir.deleteSync(recursive: true);
        });
        final id = db.create('Arrow');
        db.withDb(id, (d) {
          d.execute('CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT)');
          d.execute("INSERT INTO School VALUES(1,'Student')");
        });
        final screen = GlobalKey();
        await t.pumpWidget(
          MaterialApp(
            theme: theme(dark ? Brightness.dark : Brightness.light),
            home: Builder(
              builder: (context) => Workspace(ControlledRepository(dir.path)),
            ),
            builder: (c, child) => RepaintBoundary(key: screen, child: child),
          ),
        );
        await t.settleOrbit();
        await expectDatabase(t, 'Arrow');
        Future<void> probe(
          String label,
          Finder fn, {
          bool activate = false,
        }) async {
          final f = fn.first;
          expect(f, findsOneWidget);
          await t.ensureVisible(f);
          await t.settleOrbit();
          final target = fn.hitTestable().first;
          expect(target, findsOneWidget);
          final pos = t.getRect(target);
          final file = '$area-$dark-$label';
          final before = FocusManager.instance.primaryFocus;
          debugPrint('BOUNDS $file $pos');
          Future<void> image(String step) => capture(t, screen, '$file-$step');
          await image('rest');
          final touch = await t.startGesture(pos.center);
          await t.pump();
          await t.pump(const Duration(milliseconds: 142));
          expect(t.getRect(target), pos);
          await image('held');
          await touch.cancel();
          await t.settleOrbit();
          await image('cancel');
          expect(t.getRect(target), pos);
          expect(FocusManager.instance.primaryFocus, same(before));
          if (activate) {
            final tap = await t.startGesture(pos.center);
            await t.pump();
            await t.pump(const Duration(milliseconds: 118));
            await tap.up();
            await t.pump();
            await t.pump(const Duration(milliseconds: 56));
            await image('release');
            await t.settleOrbit();
          }
          expect(t.takeException(), isNull);
        }

        if (area == 'about') {
          await probe('menu', find.byTooltip('Menu'), activate: true);
          await probe('drawer', find.text('Databases'));
          await probe('settings', find.text('Settings'), activate: true);
          await probe('privacy', find.text('Privacy Policy'));
          await probe('help', find.text('Help & Support'));
        } else if (area == 'databases') {
          await probe(
            'picker',
            find.byKey(const ValueKey('current-database')),
            activate: true,
          );
          await probe(
            'actions',
            find.byTooltip('Manage Arrow'),
            activate: true,
          );
          await probe('rename', find.text('Rename'), activate: true);
          await probe('cancel', find.text('Cancel'), activate: true);
          expect(find.text('Rename Database'), findsNothing);
        } else {
          await probe('design', find.text('Design'), activate: true);
          if (area == 'design') {
            await probe('grip', find.byTooltip('Move School'), activate: true);
            final state = t.state<DesignerState>(find.byType(Designer));
            final x = state.positions['School'][0];
            // Movement acquires keyboard focus on pointer-down, even on a
            // cancelled touch. Verify that it takes no step, then retains focus.
            final touch = await t.startGesture(
              t.getCenter(find.byTooltip('Move right')),
            );
            await t.pump();
            await touch.cancel();
            await t.settleOrbit();
            expect(
              FocusManager.instance.primaryFocus,
              isNot(isA<FocusScopeNode>()),
            );
            expect(state.positions['School'][0], x);
            await probe('arrow', find.byTooltip('Move right'), activate: true);
            expect(state.positions['School'][0], x + 32);
            await probe('done', find.text('Done'), activate: true);
            expect(find.byTooltip('Move right'), findsNothing);
          } else if (area == 'row') {
            await probe('card', find.text('School'), activate: true);
            await probe('row', find.text('Student'), activate: true);
            expect(find.text('Student'), findsWidgets);
          } else {
            await probe('pill', find.text('New Table'), activate: true);
            await probe('field', find.byType(TextField).first, activate: true);
            await t.enterText(find.byType(TextField).last, 'ID');
            await t.settleOrbit();
            await revealControl(t, find.byTooltip('Options For ID'));
            final toggle = find.byType(Switch).first;
            expect(toggle, findsOneWidget);
            final old = t.widget<Switch>(toggle).value;
            await probe(
              'switch',
              find.ancestor(of: toggle, matching: find.byType(ListTile)),
              activate: true,
            );
            expect(t.widget<Switch>(toggle).value, !old);
          }
        }
        await t.pumpWidget(const SizedBox());
        await t.settleOrbit();
      });
    }
  }
}
