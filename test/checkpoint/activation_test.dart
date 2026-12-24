import 'package:orbit/app/workspace.dart';
import '../support/settle.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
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
  for (final dark in [false, true]) {
    for (final area in ['drawer', 'privacy', 'support']) {
      testWidgets(
        'R59.12 exit path $area cancel, release and geometry dark=$dark',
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
          addTearDown(
            () => messenger.setMockMethodCallHandler(documents, null),
          );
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
            Future<void> image(String step) =>
                capture(t, screen, '$file-$step');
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
            expect(calls, isEmpty);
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

          await probe('menu', find.byTooltip('Menu'), activate: true);
          if (area == 'drawer') {
            await probe('drawer', find.text('Databases'), activate: true);
            expect(find.byTooltip('Manage Arrow'), findsOneWidget);
            expect(calls, isEmpty);
          } else {
            await probe('settings', find.text('Settings'), activate: true);
            final row = find.text(
              area == 'privacy' ? 'Privacy Policy' : 'Help & Support',
            );
            await t.ensureVisible(row);
            await t.settleOrbit();
            final rect = t.getRect(row);
            await probe(area, row, activate: true);
            expect(calls, [area]);
            expect(t.getRect(row), rect);
          }
          await t.pumpWidget(const SizedBox());
          await t.settleOrbit();
        },
      );
    }
  }
}
