import '../support/settle.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/workspace.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/ui/controls.dart';
import 'package:orbit/ui/orbit_icons.dart';
import 'package:orbit/features/chats/drawer_tools.dart';
import 'package:orbit/features/progress/portrait.dart';
import 'package:orbit/features/progress/identity.dart';
import '../recovery_widgets_test.dart' show ControlledRepository;
import '../support/interface.dart';

void main() {
  Future<void> frame(WidgetTester t, int time) async {
    await t.pump();
    await t.pump(Duration(milliseconds: time));
  }

  for (final reduced in [false, true]) {
    testWidgets(
      'R03 keyboard reversal and anchored controls reduced=$reduced',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 820);
        addTearDown(t.view.reset);
        final dir = Directory.systemTemp.createTempSync('orbit-modes');
        addTearDown(() => dir.deleteSync(recursive: true));
        Store(dir.path)
          ..create('Ground')
          ..close();
        final repo = ControlledRepository(dir.path);
        await t.pumpWidget(
          MaterialApp(
            theme: theme(Brightness.light),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(390, 820),
                disableAnimations: reduced,
                viewInsets: const EdgeInsets.only(bottom: 290),
              ),
              child: Workspace(repo),
            ),
          ),
        );
        await t.settleOrbit();
        final field = find.byType(TextField);
        await t.enterText(field, 'SELECT 101;');
        final edit = t.widget<TextField>(field).controller!;
        edit.selection = const TextSelection(baseOffset: 2, extentOffset: 6);
        await t.settleOrbit();
        final dock = find.byKey(const ValueKey('workspace-dock'));
        for (int i = 0; i < 11; i++) {
          if (i == 10) {
            t.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
            await t.pump();
            t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
            await t.settleOrbit();
          }
          debugPrint('SAMPLE $i afterResume=${i == 10}');
          final start = t.getRect(dock), top = t.getCenter(find.text('SQL'));
          final menu = t.getCenter(find.byTooltip('Menu'));
          await t.tap(find.text('Design'));
          await frame(t, 55);
          if (!reduced) {
            expect(t.getCenter(find.byTooltip('Menu')), menu);
            expect(find.byTooltip('Menu').hitTestable(), findsOneWidget);
            expect(find.byTooltip('Run'), findsNothing);
            expect(dock, findsOneWidget);
            final layer = find.byKey(const ValueKey('canvas-layer'));
            double alpha() => t
                .widget<Opacity>(
                  find
                      .descendant(of: layer, matching: find.byType(Opacity))
                      .first,
                )
                .opacity;
            final a = alpha();
            expect(a, inExclusiveRange(0.0, 1.0));
            await t.pump(const Duration(milliseconds: 40));
            final b = alpha();
            expect(b, greaterThan(a));
            await t.tap(find.text('SQL'));
            await frame(t, 65);
            expect(alpha(), lessThan(b));
            debugPrint('MODE in=$a later=$b reverse=${alpha()}');
            await t.tap(find.text('Design'));
          }
          await t.settleOrbit();
          expect(t.getCenter(find.text('SQL')), top);
          expect(find.byTooltip('Menu'), findsOneWidget);
          expect(find.byTooltip('New Chat'), findsOneWidget);
          expect(find.text('Databases'), findsNothing);
          expect(dock, findsOneWidget);
          expect(t.getRect(dock).bottom, closeTo(start.bottom, 0.01));
          await revealControl(t, find.text('SQL'));
          expect(t.widget<TextField>(field).controller, same(edit));
          expect(
            edit.selection,
            const TextSelection(baseOffset: 2, extentOffset: 6),
          );
          expect(edit.text, 'SELECT 101;');
        }
        await t.pumpWidget(const SizedBox());
      },
    );
    testWidgets('R07 search path centre width and reversal reduced=$reduced', (
      t,
    ) async {
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 316,
                  child: OrbitDrawerTools(
                    openDatabases: () {},
                    onQuery: (_) {},
                    onSearchMode: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final glass = find
          .descendant(
            of: find.byType(OrbitDrawerTools),
            matching: find.byType(Stack),
          )
          .first;
      final glyph = find.byWidgetPredicate(
        (w) => w is OrbitIcon && w.glyph == OrbitGlyph.search,
      );
      double x() => t.getCenter(glyph.last).dx;
      for (int i = 0; i < 11; i++) {
        if (i == 10) {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          await t.pump();
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.settleOrbit();
        }
        debugPrint('SAMPLE $i afterResume=${i == 10}');
        final start = x(), h = t.getSize(glass).height;
        await t.tap(find.byTooltip('Search Chats'));
        await frame(t, 44);
        final mid = x();
        await t.settleOrbit();
        final end = x();
        expect(start - end, greaterThan(245));
        if (reduced) {
          expect(mid, end);
        } else {
          expect(mid, inExclusiveRange(end, start));
        }
        await t.enterText(find.byType(TextField), 'Ada');
        await t.tap(find.byTooltip('Close Search'));
        await frame(t, 102);
        if (!reduced) {
          final back = x();
          expect(back, inExclusiveRange(end, start));
          await t.tap(find.byTooltip('Search Chats'));
          await frame(t, 64);
          expect(x(), lessThan(back));
          expect(find.text('Ada'), findsOneWidget);
          await t.settleOrbit();
          await t.tap(find.byTooltip('Close Search'));
        }
        await t.settleOrbit();
        expect(x(), start);
        expect(t.getSize(glass).height, h);
        debugPrint('SEARCH start=$start mid=$mid end=$end height=$h');
      }
    });
    testWidgets(
      'R12 identity keeps portrait through name, sheet dismissal before pick reduced=$reduced',
      (t) async {
        final prefs = <String, dynamic>{'name': 'Luna', 'avatar': 'x'};
        var picks = 0;
        await t.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Scaffold(
                body: Column(
                  children: [
                    IdentityEditor(
                      prefs: prefs,
                      portrait: () => const ProfilePhoto(58, ''),
                      save: (key, value) async {
                        prefs[key] = value;
                      },
                      pick: (context) async {
                        expect(
                          find.text('Choose Photo', skipOffstage: false),
                          findsNothing,
                        );
                        picks++;
                        return null;
                      },
                    ),
                    const Text('Stats'),
                  ],
                ),
              ),
            ),
          ),
        );
        await t.settleOrbit();
        final avatar = find.byType(ProfilePhoto);
        final state = t.state(avatar), origin = t.getRect(avatar);
        double y() => t.getTopLeft(find.text('Stats')).dy;
        for (int i = 0; i < 11; i++) {
          if (i == 10) {
            t.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
            await t.pump();
            t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
            await t.settleOrbit();
          }
          debugPrint('SAMPLE $i afterResume=${i == 10}');
          final base = y();
          await t.tap(find.text(i.isEven ? 'Luna' : 'Nova'));
          await frame(t, 47);
          final midway = y();
          final initialSheet = t.getTopLeft(find.text('Edit Name')).dy;
          await t.settleOrbit();
          if (!reduced) {
            expect(midway, base);
            expect(
              initialSheet,
              greaterThan(t.getTopLeft(find.text('Edit Name')).dy),
            );
          } else {
            expect(midway, y());
          }
          expect(t.state(avatar), same(state));
          await t.enterText(find.byType(TextField), i.isEven ? 'Nova' : 'Luna');
          await t.tap(find.text('Save'));
          await frame(t, 42);
          expect(t.state(avatar), same(state));
          await t.settleOrbit();
          expect(y(), base);
          await t.tap(find.text(i.isEven ? 'Nova' : 'Luna'));
          await t.settleOrbit();
          await t.tap(find.text('Cancel'));
          await t.settleOrbit();
          expect(t.getRect(avatar), origin);
          await t.tap(avatar);
          await frame(t, 47);
          final photo = find.text('Choose Photo');
          final first = t.getCenter(photo);
          await t.settleOrbit();
          if (!reduced) expect(first.dy, greaterThan(t.getCenter(photo).dy));
          await t.tap(photo);
          await frame(t, 40);
          if (!reduced) expect(picks, i);
          await t.settleOrbit();
          expect(picks, i + 1);
          expect(t.state(avatar), same(state));
          expect(t.getRect(avatar), origin);
          expect(find.byType(OrbitMark), findsOneWidget);
          debugPrint('SHEET start=$initialSheet midpoint=$midway picks=$picks');
        }
      },
    );
  }
}
