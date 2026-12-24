import 'support/settle.dart';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/chats/drawer_tools.dart';
import 'package:orbit/features/designer/design.dart';
import 'package:orbit/ui/controls.dart';
import 'package:orbit/ui/launch.dart';
import 'fix9_windows_test.dart' show fonts, capture;

void main() {
  setUpAll(fonts);
  test(
    'B12 orthogonal route bypasses an intervening table, including its edges',
    () {
      const obstacles = [
        Rect.fromLTWH(90, 0, 100, 120),
        Rect.fromLTWH(70, 180, 110, 40),
      ];
      final points = routeRelationship(
        const Offset(40, 25),
        const Offset(130, 280),
        242,
        obstacles,
      );
      expect(points.first, const Offset(40, 25));
      expect(points.last, const Offset(130, 280));
      for (var i = 1; i < points.length; i++) {
        final delta = points[i] - points[i - 1];
        expect(delta.dx * delta.dy, 0);
        final leg = Rect.fromPoints(points[i - 1], points[i]).inflate(2);
        expect(obstacles.any(leg.overlaps), false);
      }
    },
  );
  for (final mode in Brightness.values) {
    testWidgets('B02 composed field border, hint and focus pixels $mode', (
      t,
    ) async {
      final boundary = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          theme: theme(mode),
          home: Scaffold(
            body: Builder(
              builder: (c) => Center(
                child: RepaintBoundary(
                  key: boundary,
                  child: ColoredBox(
                    color: Theme.of(c).scaffoldBackgroundColor,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: SizedBox(
                        width: 300,
                        child: TextField(
                          decoration: editorDecoration(c, hint: 'Name'),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      for (final focused in [false, true]) {
        if (focused) await t.tap(find.byType(TextField));
        await t.settleOrbit();
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final ratios = await t.runAsync(() async {
          const factor = 3.0;
          final image = await render.toImage(pixelRatio: factor);
          try {
            final bytes = (await image.toByteData())!;
            double luminance(int x, int y) {
              final i = 4 * (image.width * y + x);
              return Color.fromARGB(
                    255,
                    bytes.getUint8(i),
                    bytes.getUint8(i + 1),
                    bytes.getUint8(i + 2),
                  ).computeLuminance() +
                  .05;
            }

            final middle = image.height ~/ 2;
            final inner = luminance(790, middle), outer = luminance(4, middle);
            double contrast(double a, double b) => math.max(a / b, b / a);
            final border = [
              for (var x = 35; x <= 44; x++)
                math.min(
                  contrast(inner, luminance(x, middle)),
                  contrast(outer, luminance(x, middle)),
                ),
            ].reduce(math.max);
            final hint = [
              for (var x = 78; x < 240; x++)
                for (var y = middle - 21; y < middle + 21; y++)
                  contrast(inner, luminance(x, y)),
            ].reduce(math.max);
            if (capture != null) {
              final png = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(
                '$capture/field-${mode.name}-$focused.png',
              ).writeAsBytes(png!.buffer.asUint8List());
            }
            return [border, hint];
          } finally {
            image.dispose();
          }
        });
        debugPrint(
          'B02 $mode focused=$focused edge=${ratios!.first} hint=${ratios.last}',
        );
        expect(ratios.first, greaterThanOrEqualTo(3));
        expect(ratios.last, greaterThanOrEqualTo(4.5));
      }
    });
    testWidgets('B04 launch motion, theme and reduced motion $mode', (t) async {
      Widget root(bool reduced) => MaterialApp(
        theme: theme(mode),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: const LaunchMark(),
        ),
      );
      await t.pumpWidget(root(false));
      await t.pump(const Duration(milliseconds: 340));
      expect(find.byType(ShaderMask), findsOneWidget);
      await t.pump(const Duration(milliseconds: 800));
      expect(t.takeException(), isNull);
      await t.pumpWidget(root(true));
      expect(find.byType(OrbitMark), findsOneWidget);
      expect(find.byType(ShaderMask), findsNothing);
      await t.settleOrbit();
    });
  }
  testWidgets(
    'B11 reverse search before dismissal preserves one query, Clear keeps focus',
    (t) async {
      String value = '';
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: OrbitDrawerTools(
                  openDatabases: () {},
                  onQuery: (v) => value = v,
                  onSearchMode: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      final start = find.byTooltip('Search Chats');
      await t.tap(start);
      await t.settleOrbit();
      await t.enterText(find.byType(TextField), 'Ground');
      await t.settleOrbit();
      await t.tap(find.byTooltip('Close Search'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      await t.tap(start);
      await t.settleOrbit();
      expect(value, 'Ground');
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'Ground',
      );
      expect(find.text('Databases').hitTestable(), findsNothing);
      await t.tap(find.byTooltip('Clear Search'));
      await t.settleOrbit();
      expect(value, '');
      expect(
        t.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
        isTrue,
      );
    },
  );
}
