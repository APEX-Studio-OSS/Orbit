import 'support/settle.dart';
import 'package:flutter/material.dart';
import 'dart:ui' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/ui/controls.dart';
import 'package:orbit/features/progress/activity.dart';
import 'fix9_windows_test.dart' show fonts;

void main() {
  setUpAll(fonts);
  test(
    'B21 local streak, leap day, year boundary, future gaps and 52 week limits',
    () {
      final date = DateTime(2024, 3, 1);
      final model = ActivitySummary({
        '2024-02-29': 1,
        '2024-02-28': 3,
        '2023-12-31': 1,
        '2024-01-01': 2,
        '2024-01-02': 2,
        '2022-01-01': 9,
      }, date);
      expect(model.total, 18);
      expect(model.activeDays, 6);
      expect(model.streak, 2);
      expect(model.longest, 3);
      expect(model.weeks.length, 52);
      expect(model.weeks.reduce((a, b) => a + b), 9);
      expect(model.column(date), 51);
      expect(model.dayAt(51, date.weekday - 1), date);
      expect(model.dayAt(51, date.weekday), isNull);
      expect(model.column(model.start), 0);
      expect((model.cells.whereType<DateTime>().toList()..sort()).last, date);
      expect(
        model.cells.whereType<DateTime>().toSet().length,
        model.cells.whereType<DateTime>().length,
      );
    },
  );
  for (final mode in Brightness.values) {
    testWidgets(
      'B21 $mode selected date persists across periods, actual 52 weeks, picker and empty scale',
      (t) async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final previous = DateTime(now.year, now.month, now.day - 1);
        final counts = {dateKey(today): 1, dateKey(previous): 2};
        final stats = ActivitySummary(counts, today);
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(360, 740);
        addTearDown(t.view.reset);
        Widget chart(Map<String, int> data) => MaterialApp(
          theme: theme(mode),
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(1.45)),
              child: SingleChildScrollView(child: ActivityCard(data)),
            ),
          ),
        );
        await t.pumpWidget(chart(counts));
        await t.settleOrbit();
        Future<void> hit(Finder f) async {
          await t.ensureVisible(f);
          await t.settleOrbit();
          await t.tap(f);
          await t.settleOrbit();
        }

        expect(find.text(stats.describe(today, false)), findsOneWidget);
        expect(find.byTooltip('Earlier'), findsNothing);
        final control = find.bySemanticsLabel('Daily Activity');
        final node = t.getSemantics(control);
        t
            .getSemantics(control)
            .owner!
            .performAction(node.id, SemanticsAction.decrease);
        await t.settleOrbit();
        expect(find.text(stats.describe(previous, false)), findsOneWidget);
        await hit(find.text('Weekly'));
        expect(find.text(stats.describe(previous, true)), findsOneWidget);
        expect(find.byTooltip('About activity'), findsNothing);
        expect(find.bySemanticsLabel('Weekly Activity'), findsOneWidget);
        await hit(find.text('Daily'));
        expect(find.text(stats.describe(previous, false)), findsOneWidget);
        expect(find.byTooltip('Later'), findsNothing);
        t
            .getSemantics(control)
            .owner!
            .performAction(
              t.getSemantics(control).id,
              SemanticsAction.increase,
            );
        await t.settleOrbit();
        expect(find.text(stats.describe(today, false)), findsOneWidget);
        await hit(find.byTooltip('Choose Activity Date'));
        expect(find.byType(DatePickerDialog), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.settleOrbit();
        await t.pumpWidget(chart({}));
        await t.settleOrbit();
        expect(find.text('52 weeks · Select a date'), findsNothing);
        expect(find.textContaining('0 attempts'), findsWidgets);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
