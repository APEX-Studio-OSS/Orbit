import 'package:flutter/foundation.dart' show SynchronousFuture;
import '../support/settle.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:orbit/features/progress/activity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/domain/models.dart';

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

class _Local extends DefaultMaterialLocalizations {
  @override
  String formatMonthYear(DateTime date) =>
      'মাস${date.month} ${formatYear(date)}';
}

class _Translate extends LocalizationsDelegate<MaterialLocalizations> {
  @override
  bool isSupported(Locale l) => true;
  @override
  Future<MaterialLocalizations> load(Locale l) => SynchronousFuture(_Local());
  @override
  bool shouldReload(_Translate o) => false;
}

void main() {
  for (final local in [false, true]) {
    testWidgets(
      'R59 month edges all weekdays, leap day, partial weeks, history, localization=$local',
      (t) async {
        final days = <int, DateTime>{};
        for (int y = 2026; y <= 2028; y++) {
          for (int m = 1; m <= 12; m++) {
            final d = DateTime(y, m);
            days[d.weekday] = d;
          }
        }
        expect(days.keys.length, 7);
        for (final day in [...days.values, DateTime(2028, 2, 29)]) {
          final counts = {
            dateKey(day): 4,
            dateKey(day.subtract(const Duration(days: 1))): 22,
          };
          final s = ActivitySummary(counts, day);
          int n = 0;
          for (int c = 51; c >= 0; c--) {
            for (int r = 6; r >= 0; r--) {
              final d = day.subtract(
                Duration(days: (51 - c) * 7 + day.weekday - r - 1),
              );
              final cell = s.dayAt(c, r);
              expect(cell, d.isAfter(day) ? null : d);
              if (cell != null) n += counts[dateKey(cell)] ?? 0;
            }
          }
          expect(n, 26);
          expect(s.weeks.reduce((a, b) => a + b), 26);
          for (final w in [320.0, 480.0, 712.0]) {
            await t.pumpWidget(
              MaterialApp(
                localizationsDelegates: [if (local) _Translate()],
                home: Scaffold(
                  body: SizedBox(
                    width: w,
                    child: ActivityCard(
                      counts,
                      key: ValueKey(day),
                      clock: () => day,
                    ),
                  ),
                ),
              ),
            );
            await t.settleOrbit();
            final l = local ? _Local() : const DefaultMaterialLocalizations();
            final label = l.formatMonthYear(day).characters.take(3).toString();
            final newest = find.text(label);
            expect(newest, findsWidgets);
            final rects = newest
                .evaluate()
                .map((e) => t.getRect(find.byElementPredicate((v) => v == e)))
                .toList();
            expect(
              rects.any(
                (r) => r.left >= 0 && r.right <= w && r.right > w - 100,
              ),
              isTrue,
              reason: '$rects $day $w',
            );
            expect(find.text('26'), findsOneWidget);
            expect(find.textContaining('4 attempts'), findsOneWidget);
            if (w == 320) {
              final list = find.byType(SingleChildScrollView);
              await t.drag(list, const Offset(132, 0));
              await t.settleOrbit();
              await t.tap(find.text('Weekly'));
              await t.settleOrbit();
              expect(
                find.textContaining('26 attempts'),
                day.weekday == 1 ? findsNothing : findsOneWidget,
              );
              await t.tap(find.text('Daily'));
              await t.settleOrbit();
              await t.drag(list, const Offset(-380, 0));
              await t.settleOrbit();
            }
          }
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
