import 'package:orbit/app/workspace.dart';
import '../support/settle.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:orbit/ui/action_surfaces.dart';
import 'package:orbit/ui/orbit_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/ui/controls.dart';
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
  for (final count in [1]) {
    for (final reduced in [true, false]) {
      testWidgets('R54 editor geometry repeats through resume reduced=$reduced', (
        t,
      ) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 844);
        addTearDown(t.view.reset);
        final dir = Directory.systemTemp.createTempSync('orbit-row-count-');
        final db = Store(dir.path);
        addTearDown(() {
          db.close();
          dir.deleteSync(recursive: true);
        });
        final pid = db.create('Arrow');
        db.withDb(pid, (d) {
          d.execute(
            'CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT,Roll INTEGER,Grade TEXT)',
          );
          for (var i = 1; i <= count; i++) {
            d.execute("INSERT INTO School VALUES (?, ?, ?, 'A')", [
              i,
              'মীরা $i',
              i + 20,
            ]);
          }
        });
        final repo = ControlledRepository(dir.path);
        await t.pumpWidget(
          MaterialApp(
            theme: theme(reduced ? Brightness.dark : Brightness.light),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(390, 844),
                disableAnimations: reduced,
                textScaler: TextScaler.linear(count == 4 ? 1.6 : 1),
              ),
              child: Directionality(
                textDirection: count == 4
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: Workspace(repo),
              ),
            ),
          ),
        );
        await t.settleOrbit();
        await revealControl(t, find.text('Design'));
        await revealControl(t, find.text('School'));

        final header = find.descendant(
          of: find.byType(ListTile),
          matching: find.text('মীরা 1'),
        );
        final add = find.byKey(const ValueKey('add-row-card'));
        double extent() => t.getTopLeft(add).dy - t.getTopLeft(header).dy;
        for (int i = 0; i < 11; i++) {
          if (i == 10) {
            t.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
            await t.pump();
            t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
            await t.settleOrbit();
          }
          final a = extent();
          await t.tap(header);
          await t.pump();
          for (int tick = 0; tick < 6; tick++) {
            await t.pump(const Duration(milliseconds: 20));
            if (i == 0) debugPrint('TICK $tick extent=${extent()}');
          }
          final mid = extent();
          await t.settleOrbit();
          final b = extent();
          debugPrint('EXPAND $i $a -> $mid -> $b');
          expect(b, greaterThan(a + 60));
          if (reduced) {
            expect(mid, closeTo(b, .2));
          } else {
            expect(mid, greaterThan(a));
            expect(mid, lessThan(b));
          }
          await t.tap(header);
          await t.pump();
          for (int tick = 0; tick < 6; tick++) {
            await t.pump(const Duration(milliseconds: 20));
            if (i == 0) debugPrint('TICK $tick extent=${extent()}');
          }
          final back = extent();
          await t.settleOrbit();
          if (reduced) {
            expect(back, closeTo(a, .2));
          } else {
            expect(back, greaterThan(a));
            expect(back, lessThan(b));
          }
          expect(extent(), closeTo(a, .2));
        }
        await t.pumpWidget(const SizedBox.shrink());
        await t.settleOrbit();
      });
    }
  }
  for (final dark in [false, true]) {
    testWidgets(
      'R59 grouped sheet cancellation 11 presses after resume dark=$dark',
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
                    highContrast: true,
                  ),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Builder(
                      builder: (c) => OrbitSheetFrame(
                        title: 'Animations',
                        body: orbitActions(c, const [
                          OrbitChoice('rename', 'Rename', OrbitGlyph.edit),
                          OrbitChoice('restore', 'Restore', OrbitGlyph.plus),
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

        for (int i = 0; i < 11; i++) {
          if (i == 10) {
            t.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
            await t.pump();
            t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
            await t.settleOrbit();
          }
          final label = find.text('Delete Permanently');
          final bounds = t.getRect(label);
          if (i == 0) await capture(t, key, 'rest-$dark');
          for (final choice
              in (i == 0
                  ? ['Rename', 'Restore', 'Delete Permanently']
                  : ['Delete Permanently'])) {
            final touch = await t.startGesture(t.getCenter(find.text(choice)));
            await t.pump();
            await t.pump(const Duration(milliseconds: 60));
            if (i == 0 || i == 1 || i == 10) {
              await capture(t, key, '$i-$choice-$dark');
            }
            expect(t.getRect(label), bounds);
            await touch.cancel();
            await t.settleOrbit();
            expect(calls, 0);
            expect(t.getRect(label), bounds);
          }
          if (i == 10) await capture(t, key, 'cancel-$dark');
        }
        await t.tap(find.text('Delete Permanently'));
        await t.settleOrbit();
        expect(calls, 1);
      },
    );
  }
}
