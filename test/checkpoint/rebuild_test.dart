import 'package:orbit/app/workspace.dart';
import '../support/settle.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/ui/controls.dart';
import 'package:orbit/data/store.dart';
import '../support/interface.dart';
import '../recovery_widgets_test.dart' show ControlledRepository;

void main() {
  testWidgets("Database picker identity during the two motion directions", (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(412, 892);
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('orbit-frames-');
    final db = Store(dir.path);
    addTearDown(() {
      db.close();
      dir.deleteSync(recursive: true);
    });
    final id = db.create('Arrow');
    db.withDb(id, (d) {
      d.execute('CREATE TABLE School(ID INTEGER PRIMARY KEY)');
    });
    await t.pumpWidget(
      MaterialApp(
        theme: theme(Brightness.light),
        home: Workspace(ControlledRepository(dir.path)),
      ),
    );
    await t.settleOrbit();
    await expectDatabase(t, 'Arrow');
    for (final name in ['Design', 'SQL', 'Design', 'SQL']) {
      await t.tap(find.text(name).hitTestable().first);
      await t.pump();
      final versions = <Widget>{};
      final tools = <Widget>{};
      final cards = <Widget>{};
      final dots = <Widget>{};
      final fields = <Widget>{};
      for (int i = 0; i < 18; i++) {
        await t.pump(const Duration(milliseconds: 16));
        tools.addAll(t.widgetList(find.byTooltip('Zoom In')));
        cards.addAll(t.widgetList(find.text('School')));
        fields.addAll(t.widgetList(find.byType(TextField)));
        dots.addAll(
          t.widgetList(
            find.byWidgetPredicate(
              (w) =>
                  w is CustomPaint &&
                  w.painter.runtimeType.toString() == '_Dots',
            ),
          ),
        );
        versions.add(t.widget(find.byKey(const ValueKey('current-database'))));
      }
      debugPrint(
        '$name, distinct picker configurations in 18 vsync samples = ${versions.length}',
      );
      debugPrint(
        '$name zoomControls=${tools.length} tableTitles=${cards.length} dots=${dots.length} fields=${fields.length}',
      );
      expect(
        [tools.length, cards.length, dots.length, fields.length],
        [1, 1, 1, 1],
        reason: 'Idle controls and canvas must stay stable across ticks.',
      );
      expect(
        versions.length,
        1,
        reason: 'The stable picker must not rebuild each tick.',
      );
      await t.settleOrbit();
      expect(find.text(name), findsWidgets);
      await expectDatabase(t, 'Arrow');
    }
    await t.pumpWidget(const SizedBox());
    await t.settleOrbit();
  });
}
