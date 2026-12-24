import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/workspace.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/ui/controls.dart';

import 'fix9_windows_test.dart' show fonts;
import 'recovery_widgets_test.dart' show ControlledRepository;
import 'support/settle.dart';

/// A larger multiplier for small type, tapering above body text sizes.
class _ScaledBody extends TextScaler {
  const _ScaledBody(this.factor);
  final double factor;
  @override
  double get textScaleFactor => factor;
  @override
  double scale(double fontSize) =>
      fontSize + (factor - 1) * fontSize.clamp(0, 14);
}

void main() {
  setUpAll(fonts);
  for (final (w, h, dpr, scale) in const [
    (320, 662, 3.0, 2.0),
    (400, 880, 2.625, 1.3),
    (700, 390, 2.0, 1.5),
    (700, 281, 2.625, 1.3),
    (700, 281, 2.625, 2.0),
    (600, 960, 1.5, 1.5),
    (1280, 800, 1.0, 1.3),
    (1600, 900, 1.5, 2.0),
  ]) {
    for (final dark in [true, false]) {
      final name = 'risk-$w-$h-$scale-$dark';
      testWidgets(
        'C09 C14 $name nonlinear type, mixed scripts and modal resize',
        (t) async {
          t.view.devicePixelRatio = dpr;
          t.view.physicalSize = Size(w.toDouble(), h.toDouble()) * dpr;
          addTearDown(t.view.reset);
          final dir = Directory.systemTemp.createTempSync('orbit-risk-');
          addTearDown(() => dir.deleteSync(recursive: true));
          Store(dir.path)
            ..create('Arrow')
            ..close();
          final key = GlobalKey();
          await t.pumpWidget(
            MaterialApp(
              theme: theme(dark ? Brightness.dark : Brightness.light),
              home: Workspace(ControlledRepository(dir.path)),
              builder: (context, child) => RepaintBoundary(
                key: key,
                child: Directionality(
                  textDirection: dark ? TextDirection.rtl : TextDirection.ltr,
                  child: MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      padding: const EdgeInsets.only(top: 16, bottom: 12),
                      textScaler: _ScaledBody(scale),
                      highContrast: dark,
                    ),
                    child: child!,
                  ),
                ),
              ),
            ),
          );
          await t.settleOrbit();
          final field = find.byType(TextField).hitTestable().last;
          const value = "SELECT 'মীরা' AS Student;";
          await t.enterText(field, value);
          final controller = t.widget<TextField>(field).controller!;
          controller.value = controller.value.copyWith(
            selection: const TextSelection.collapsed(offset: 12),
            composing: const TextRange(start: 8, end: 12),
          );
          await t.pump();
          await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await t.sendKeyEvent(LogicalKeyboardKey.enter);
          await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await t.settleOrbit();
          expect(controller.text, value);
          expect(
            controller.value.composing,
            const TextRange(start: 8, end: 12),
          );
          final run = find.byTooltip('Run').hitTestable();
          expect(t.getSize(run).shortestSide, greaterThanOrEqualTo(48));
          final picker = find
              .byKey(const ValueKey('current-database'))
              .hitTestable();
          expect(picker, findsOneWidget);
          controller.clearComposing();
          await t.tap(picker, kind: ui.PointerDeviceKind.mouse);
          await t.settleOrbit();
          final manage = find.byTooltip('Manage Arrow').hitTestable();
          expect(manage, findsOneWidget);
          await t.tap(manage, kind: ui.PointerDeviceKind.mouse);
          await t.settleOrbit();
          final dialog = find.byType(BottomSheet);
          expect(dialog, findsOneWidget);
          final before = t.element(dialog);
          for (final width in [599, 600, 839, 840, 1199, 1200, w]) {
            t.view.physicalSize = Size(width.toDouble(), h.toDouble()) * dpr;
            await t.settleOrbit();
            expect(t.takeException(), isNull);
            expect(t.element(dialog), same(before));
            expect(controller.text, value);
          }
          final folder = Platform.environment['ORBIT_CAPTURE'];
          if (folder != null) {
            final box =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            await t.runAsync(() async {
              final image = await box.toImage(pixelRatio: dpr);
              try {
                final data = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await File(
                  '$folder/$name.png',
                ).writeAsBytes(data!.buffer.asUint8List());
              } finally {
                image.dispose();
              }
            });
          }
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.settleOrbit();
          expect(dialog, findsNothing);
          expect(manage, findsOneWidget);
          await t.tap(find.byTooltip('Back').hitTestable());
          await t.settleOrbit();
          expect(t.widget<TextField>(field).controller, same(controller));
          expect(controller.text, value);
          await t.pumpWidget(const SizedBox());
          await t.settleOrbit();
        },
      );
    }
  }
}
