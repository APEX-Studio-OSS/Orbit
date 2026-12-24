import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/main.dart';
import 'recovery_widgets_test.dart' show ControlledRepository;
import 'support/settle.dart';

Future<void> launch(WidgetTester t, Size size) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  final dir = Directory.systemTemp.createTempSync('orbit-window-');
  addTearDown(() => dir.deleteSync(recursive: true));
  Store(dir.path)
    ..create('Arrow')
    ..close();
  await t.pumpWidget(Orbit(ControlledRepository(dir.path)));
  await t.settleOrbit();
}

void main() {
  testWidgets('C10 hardware paste replaces selection once without submitting', (
    t,
  ) async {
    int reads = 0;
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.getData') {
        reads++;
        return {'text': 'মীরা'};
      }
      if (c.method == 'Clipboard.hasStrings') return {'value': true};
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await launch(t, const Size(412, 892));
    final field = find.byType(TextField).hitTestable().first;
    await t.enterText(field, "SELECT 'old';");
    final controller = t.widget<TextField>(field).controller!;
    controller.selection = const TextSelection(baseOffset: 8, extentOffset: 11);
    await t.pump();
    expect(reads, 0);
    await t.sendKeyEvent(LogicalKeyboardKey.paste);
    await t.settleOrbit();
    expect(controller.text, "SELECT 'মীরা';");
    expect(reads, 1);
    expect(
      controller.selection,
      TextSelection.collapsed(offset: "SELECT 'মীরা".length),
    );
    expect(find.byTooltip('Run').hitTestable(), findsOneWidget);
    controller.selection = const TextSelection(baseOffset: 8, extentOffset: 12);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyV);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.settleOrbit();
    expect(controller.text, "SELECT 'মীরা';");
    expect(reads, 2);
    expect(find.byTooltip('Run').hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.settleOrbit();
  });
  testWidgets(
    'C09 hinge chooses usable pane before sidebar and preserves draft on resize',
    (t) async {
      await launch(t, const Size(900, 740));
      final field = find.byType(TextField).hitTestable().last;
      await t.enterText(field, 'SELECT 801;');
      final controller = t.widget<TextField>(field).controller!;
      controller.selection = const TextSelection(
        baseOffset: 7,
        extentOffset: 10,
      );
      await t.settleOrbit();
      t.view.displayFeatures = const [
        ui.DisplayFeature(
          bounds: Rect.fromLTWH(440, 0, 20, 740),
          type: ui.DisplayFeatureType.hinge,
          state: ui.DisplayFeatureState.postureHalfOpened,
        ),
      ];
      await t.settleOrbit();
      expect(t.takeException(), isNull);
      final run = find.byTooltip('Run').hitTestable();
      expect(run, findsOneWidget);
      expect(t.getRect(run).right, lessThanOrEqualTo(440));
      expect(t.getSize(field).width, greaterThan(220));
      expect(find.byTooltip('Search Chats').hitTestable(), findsNothing);
      t.view.displayFeatures = const [
        ui.DisplayFeature(
          bounds: Rect.fromLTWH(0, 360, 900, 20),
          type: ui.DisplayFeatureType.hinge,
          state: ui.DisplayFeatureState.postureHalfOpened,
        ),
      ];
      await t.settleOrbit();
      expect(t.getRect(run).bottom, lessThanOrEqualTo(360));
      expect(controller.text, 'SELECT 801;');
      t.view.resetDisplayFeatures();
      for (final w in [599, 600, 599, 839, 840, 839, 1199, 1200, 1199]) {
        t.view.physicalSize = Size(w.toDouble(), 740);
        await t.settleOrbit();
        expect(t.takeException(), isNull);
        expect(t.widget<TextField>(field).controller, same(controller));
        expect(controller.text, 'SELECT 801;');
        expect(
          controller.selection,
          const TextSelection(baseOffset: 7, extentOffset: 10),
        );
        expect(find.byTooltip('Run').hitTestable(), findsOneWidget);
        debugPrint('C09 width=$w selection intact');
      }
      await t.pumpWidget(const SizedBox());
      await t.settleOrbit();
    },
  );
}
