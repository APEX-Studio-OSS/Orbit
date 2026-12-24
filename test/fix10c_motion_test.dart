import 'dart:io';
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/workspace.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/ui/controls.dart';
import 'recovery_widgets_test.dart' show ControlledRepository;
import 'support/settle.dart';

void main() {
  testWidgets(
    'C13 an immediate in-flight guard keeps the accepted press visible and suppresses repeat actions',
    (t) async {
      final busy = ValueNotifier(false);
      addTearDown(busy.dispose);
      int accepted = 0;
      final boundary = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          theme: theme(Brightness.light),
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: boundary,
                child: ValueListenableBuilder(
                  valueListenable: busy,
                  builder: (_, blocked, child) => OrbitInk(
                    onTap: blocked
                        ? null
                        : () {
                            accepted++;
                            busy.value = true;
                          },
                    borderRadius: BorderRadius.circular(18),
                    child: const SizedBox(
                      width: 220,
                      height: 56,
                      child: Center(child: Text('Confirm')),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      Future<int> luminance(String label) async {
        final box =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        return (await t.runAsync(() async {
          final image = await box.toImage();
          try {
            final data = await image.toByteData();
            final dest = Platform.environment['ORBIT_CAPTURE'];
            if (dest != null) {
              final png = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(
                '$dest/guard-$label.png',
              ).writeAsBytes(png!.buffer.asUint8List());
            }
            return data!.getUint8((28 * 220 + 30) * 4 + 3);
          } finally {
            image.dispose();
          }
        }))!;
      }

      final initial = await luminance('rest');
      await t.tap(find.text('Confirm'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 32));
      expect(accepted, 1);
      final amount = await luminance('release');
      await t.tap(find.text('Confirm'));
      await t.settleOrbit();
      expect(accepted, 1);
      expect(await luminance('settled'), initial);
      expect(
        amount,
        greaterThan(initial),
        reason:
            'Disabling a submitted action erased all visible feedback before paint',
      );
    },
  );

  for (final dark in [false, true]) {
    testWidgets(
      'C13 R59.07 same Privacy row, quick taps, resume and cancellation dark=$dark',
      (t) async {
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
        final calls = <String>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(documents, (method) async {
          if (method.method == 'website') {
            calls.add(method.arguments as String);
          }
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(documents, null));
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

        for (final target in [find.byTooltip('Menu'), find.text('Settings')]) {
          await t.tap(target.hitTestable().first);
          await t.settleOrbit();
        }
        final target = find.text('Privacy Policy');
        await t.ensureVisible(target);
        await t.settleOrbit();
        final bounds = t.getRect(target);
        final saveTo = Platform.environment['ORBIT_CAPTURE'];
        Future<Uint8List> sample(String id) async {
          expect(t.getRect(target), bounds);
          final layer =
              screen.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final bytes = await t.runAsync(() async {
            final image = await layer.toImage();
            try {
              if (saveTo != null) {
                final png = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await File(
                  '$saveTo/repeat-$dark-$id.png',
                ).writeAsBytes(png!.buffer.asUint8List());
              }
              return (await image.toByteData())!.buffer.asUint8List();
            } finally {
              image.dispose();
            }
          });
          return bytes!;
        }

        final rest = await sample('origin');
        int changed(Uint8List pixels) {
          int count = 0;
          for (
            int y = bounds.center.dy.floor() - 14;
            y < bounds.center.dy.floor() + 14;
            y++
          ) {
            for (int x = 60; x < 352; x++) {
              final i = (y * 412 + x) * 4;
              if ((pixels[i] - rest[i]).abs() +
                      (pixels[i + 1] - rest[i + 1]).abs() +
                      (pixels[i + 2] - rest[i + 2]).abs() >
                  4) {
                count++;
              }
            }
          }
          return count;
        }

        for (var n = 1; n <= 11; n++) {
          if (n == 11) {
            for (final state in [
              AppLifecycleState.inactive,
              AppLifecycleState.hidden,
              AppLifecycleState.paused,
              AppLifecycleState.hidden,
              AppLifecycleState.inactive,
              AppLifecycleState.resumed,
            ]) {
              t.binding.handleAppLifecycleStateChanged(state);
            }
            await t.settleOrbit();
          }
          final track = [1, 2, 10, 11].contains(n);
          final g = await t.startGesture(bounds.center);
          await g.up();
          await t.pump();
          await t.pump(const Duration(milliseconds: 32));
          if (track) {
            final count = changed(await sample('tap-$n'));
            debugPrint('C13 $dark activation=$n changed=$count region=$bounds');
            expect(count, greaterThan(1300));
          }
          await t.settleOrbit();
          expect(calls, List.filled(n, 'privacy'));
          if (track) expect(changed(await sample('rest-$n')), 0);
        }
        final hold = await t.startGesture(bounds.center);
        await t.pump();
        await t.pump(const Duration(milliseconds: 38));
        expect(changed(await sample('in')), greaterThan(1300));
        await t.pump(const Duration(milliseconds: 120));
        expect(changed(await sample('held')), greaterThan(1300));
        await hold.moveBy(const Offset(-300, 0));
        await hold.cancel();
        await t.settleOrbit();
        expect(changed(await sample('cancel')), 0);
        expect(calls.length, 11);
        await t.pumpWidget(const SizedBox());
        await t.settleOrbit();
      },
    );
  }
}
