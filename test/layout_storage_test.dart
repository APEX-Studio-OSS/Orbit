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

class _Writes extends ControlledRepository {
  _Writes(super.root);
  int writes = 0;
  @override
  Future<dynamic> call(String op, String pid, [Json data = const {}]) {
    if (op == 'state') writes++;
    return super.call(op, pid, data);
  }
}

void main() {
  testWidgets(
    'R60 same names, failed disk write, retry and two cold layout reads',
    (t) async {
      final dir = Directory.systemTemp.createTempSync('orbit-layout-');
      final repo = _Writes(dir.path);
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
      await icon('Move Teachers');
      final before = coords();
      await t.pump(const Duration(milliseconds: 500));
      await t.settleOrbit();
      repo.failSaves = true;
      await icon('Move right');
      await tap('Done');
      await t.pump(const Duration(milliseconds: 450));
      await t.settleOrbit();
      expect(find.textContaining('Draft unsaved'), findsOneWidget);
      await openDatabases(t);
      expect(find.text('Ground'), findsNothing);
      expect(coords(), [before[0] + 32, before[1]]);
      repo.failSaves = false;
      await tap('Retry');
      await t.pump(const Duration(milliseconds: 450));
      await t.settleOrbit();
      expect(find.textContaining('Draft unsaved'), findsNothing);
      final selected = coords();
      await openDatabases(t);
      await tap('Ground');
      await expectDatabase(t, 'Ground');
      expect(coords(), before);
      await icon('Move Teachers');
      await icon('Move down');
      await tap('Done');
      final other = coords();
      expect(other, [before[0], before[1] + 32]);
      await openDatabases(t);
      await tap('Arrow');
      await expectDatabase(t, 'Arrow');
      expect(coords(), selected);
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
      debugPrint(
        'LAYOUT serialized calls including failures, switches and draft=${repo.writes} SQL submissions=${repo.submits}',
      );
    },
  );
}
