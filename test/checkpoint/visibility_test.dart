import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/keyboard_rotation.dart';

void main() {
  for (final which in [
    'active',
    'transient',
    'reconnect',
    'late',
    'settled',
    'acted',
    'dismissed',
    'lost',
    'key',
    'other',
    'resized',
    'pause',
  ]) {
    testWidgets('Keyboard recovery $which', (t) async {
      if (t.binding.lifecycleState != AppLifecycleState.resumed) {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 840);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        const MaterialApp(
          home: KeyboardRotation(
            child: Scaffold(body: Column(children: [TextField(), TextField()])),
          ),
        ),
      );
      final field = find.byType(TextField).first;
      await t.showKeyboard(field);
      await t.pump();
      t.view.viewInsets = const FakeViewPadding(bottom: 276);
      await t.pump();
      if (which == 'dismissed') {
        t.view.resetViewInsets();
        await t.pump();
      }
      t.testTextInput.log.clear();
      if (which == 'transient' || which == 'reconnect') {
        t.view.resetViewInsets();
      }
      t.view.physicalSize = which == 'resized'
          ? const Size(390, 743)
          : const Size(840, 390);
      t.view.resetViewInsets();
      await t.pump();
      if (which == 'reconnect') {
        t.view.viewInsets = const FakeViewPadding(bottom: 170);
        await t.pump(const Duration(milliseconds: 45));
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump(const Duration(milliseconds: 90));
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        t.view.resetViewInsets();
        await t.pump();
      }
      if (['late', 'settled', 'acted'].contains(which)) {
        await t.pump(const Duration(milliseconds: 1500));
        expect(
          t.testTextInput.log.where((c) => c.method == 'TextInput.show'),
          hasLength(1),
        );
        t.view.viewInsets = const FakeViewPadding(bottom: 170);
        await t.pump();
        if (which == 'settled') await t.pump(const Duration(milliseconds: 700));
        if (which == 'acted') {
          await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        }
        t.view.resetViewInsets();
        await t.pump();
      }
      if (which == 'lost') FocusManager.instance.primaryFocus!.unfocus();
      if (which == 'key') await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      if (which == 'other') await t.showKeyboard(find.byType(TextField).last);
      if (which == 'pause') {
        for (final s in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          t.binding.handleAppLifecycleStateChanged(s);
        }
      }
      await t.pump();
      t.testTextInput.log.clear();
      await t.pump(const Duration(milliseconds: 640));
      expect(
        t.testTextInput.log.where((c) => c.method == 'TextInput.show'),
        hasLength(
          ['active', 'transient', 'reconnect', 'late'].contains(which) ? 1 : 0,
        ),
      );
      if (which == 'pause') {
        for (final s in [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          t.binding.handleAppLifecycleStateChanged(s);
        }
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }
}
