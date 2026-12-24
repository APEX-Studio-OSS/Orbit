import 'package:orbit/app/workspace.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/features/designer/design.dart';
import 'package:orbit/main.dart';
import 'recovery_widgets_test.dart' show ControlledRepository;
import 'support/interface.dart';
import 'support/settle.dart';

class _LayoutRepository extends ControlledRepository {
  _LayoutRepository(super.root);
  int writes = 0;
  @override
  Future<dynamic> call(String op, String pid, [Json data = const {}]) {
    if (op == 'state') writes++;
    return super.call(op, pid, data);
  }
}

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'R60 hold coalescing across sheets, drawer, database and lifecycle, two cold reads reduced=$reduced',
      (t) async {
        final dir = Directory.systemTemp.createTempSync('orbit-layout-');
        final repo = _LayoutRepository(dir.path);
        final db = Store(dir.path);
        addTearDown(() {
          db.close();
          dir.deleteSync(recursive: true);
        });
        if (!t.testTextInput.isRegistered) {
          t.testTextInput.register();
          addTearDown(t.testTextInput.unregister);
        }
        final arrow = db.create('Arrow');
        final ground = db.create('Ground', select: false);
        for (final pid in [arrow, ground]) {
          db.withDb(pid, (d) {
            d.execute(
              'CREATE TABLE Teachers(id INTEGER PRIMARY KEY, mentor INTEGER REFERENCES Teachers(id))',
            );
            d.execute('INSERT INTO Teachers(id) VALUES(?)', [
              pid == arrow ? 101 : 202,
            ]);
          });
        }
        t.binding.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(disableAnimations: reduced);
        addTearDown(
          t.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await t.pumpWidget(Orbit(repo));
        await t.settleOrbit();
        await t.enterText(find.byType(TextField), 'SELECT 801;');
        await t.pump(const Duration(milliseconds: 420));
        await t.settleOrbit();
        Future<void> tap(String s) => revealControl(t, find.text(s));
        Future<void> icon(String s) => revealControl(t, find.byTooltip(s));
        DesignerState state() => t.state<DesignerState>(find.byType(Designer));
        List<dynamic> coords() => List.of(state().positions['Teachers']);
        await tap('Design');
        final start = coords();
        for (final name in ['picker', 'drawer', 'background', 'resume']) {
          await icon('Fit All Tables');
          await icon('Move Teachers');
          final base = coords();
          final hold = await t.startGesture(
            t.getCenter(find.byTooltip('Move right')),
          );
          await t.pump();
          final before = repo.writes;
          final builds = <String, int>{};
          final old = debugOnRebuildDirtyWidget;
          debugOnRebuildDirtyWidget = (element, once) {
            old?.call(element, once);
            if (element.widget is Workspace || element.widget is Designer) {
              final type = element.widget.runtimeType.toString();
              builds[type] = (builds[type] ?? 0) + 1;
            }
          };
          try {
            await t.pump(const Duration(milliseconds: 351));
            for (int i = 0; i < 20; i++) {
              await t.pump(const Duration(milliseconds: 110));
            }
          } finally {
            debugOnRebuildDirtyWidget = old;
          }
          debugPrint(
            'PROFILE $name accepted=${(coords()[0] - base[0]) / 32} writes=${repo.writes - before} workspace=${builds["Workspace"] ?? 0} designer=${builds["Designer"] ?? 0}',
          );
          expect(builds['Workspace'] ?? 0, lessThan(3));
          expect(coords(), [base[0] + 21 * 32, base[1]]);
          expect(repo.writes - before, lessThanOrEqualTo(1));
          final finalPos = coords();
          if (name == 'picker') await openDatabases(t);
          if (name == 'drawer') await icon('Menu');
          if (name == 'background') {
            for (final phase in [
              AppLifecycleState.inactive,
              AppLifecycleState.hidden,
              AppLifecycleState.paused,
              AppLifecycleState.hidden,
              AppLifecycleState.inactive,
              AppLifecycleState.resumed,
            ]) {
              t.binding.handleAppLifecycleStateChanged(phase);
              await t.pump();
            }
          }
          if (name == 'resume') await tap('Done');
          await t.pump(const Duration(milliseconds: 800));
          await hold.up();
          await t.settleOrbit();
          if (name == 'picker') {
            await tap('Ground');
            await expectDatabase(t, 'Ground');
            expect(coords(), start);
            await t.pump(const Duration(seconds: 2));
            expect(coords(), start);
            await openDatabases(t);
            await tap('Arrow');
            await expectDatabase(t, 'Arrow');
          }
          if (name == 'drawer') {
            await t.binding.handlePopRoute();
            await t.settleOrbit();
          }
          if (find.byTooltip('Move right').evaluate().isNotEmpty) {
            await tap('Done');
          }
          await t.pump(const Duration(seconds: 1));
          await t.settleOrbit();
          expect(coords(), finalPos);
          final count = repo.writes;
          await t.pump(const Duration(seconds: 2));
          expect(repo.writes, count);
        }
        final selected = coords();
        final other = start;
        await tap('SQL');
        expect(
          t.widget<TextField>(find.byType(TextField)).controller!.text,
          'SELECT 801;',
        );
        await t.pump(const Duration(milliseconds: 450));
        await t.settleOrbit();
        await t.pumpWidget(const SizedBox());
        for (int i = 0; i < 2; i++) {
          final reader = Store(dir.path);
          try {
            for (final pid in [arrow, ground]) {
              final state = reader.home(select: pid)['state'];
              expect(
                state['positions']['Teachers'],
                pid == arrow ? selected : other,
              );
              reader.withDb(pid, (d) {
                expect(
                  d.select('SELECT id FROM Teachers').single['id'],
                  pid == arrow ? 101 : 202,
                );
                expect(d.select('PRAGMA foreign_key_check'), isEmpty);
                expect(
                  d.select('PRAGMA integrity_check').single.values.single,
                  'ok',
                );
                expect(
                  d.select('PRAGMA foreign_key_list(Teachers)'),
                  hasLength(1),
                );
              });
            }
          } finally {
            reader.close();
          }
        }
        expect(repo.submits, 0);
      },
    );
  }
}
