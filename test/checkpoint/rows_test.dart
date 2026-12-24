import '../support/settle.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:orbit/ui/action_surfaces.dart';
import 'package:orbit/ui/orbit_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/ui/controls.dart';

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

void main() {
  for (final dark in [false, true]) {
    for (final still in [false, true]) {
      testWidgets(
        'R59 mask edges, fast release, semantic activation, cancel, drag and disable. dark=$dark high contrast reduced=$still',
        (t) async {
          t.view.physicalSize = const Size(360, 660);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          final key = GlobalKey();
          int tapped = 0;
          final enabled = ValueNotifier(true);
          addTearDown(enabled.dispose);
          await t.pumpWidget(
            MaterialApp(
              theme: theme(dark ? Brightness.dark : Brightness.light),
              home: Scaffold(
                body: Builder(
                  builder: (c) => MediaQuery(
                    data: MediaQuery.of(c).copyWith(
                      highContrast: true,
                      disableAnimations: still,
                      accessibleNavigation: still,
                      textScaler: TextScaler.linear(2),
                    ),
                    child: RepaintBoundary(
                      key: key,
                      child: ColoredBox(
                        color: Theme.of(c).colorScheme.surface,
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            Surface(
                              Column(
                                children: [
                                  for (int i = 0; i < 3; i++) ...[
                                    if (i != 0) const Divider(height: 1),
                                    ValueListenableBuilder<bool>(
                                      valueListenable: enabled,
                                      builder: (c, on, _) => ListTile(
                                        title: Text('Row $i'),
                                        leading: const Icon(Icons.folder),
                                        trailing: const Icon(
                                          Icons.navigate_next,
                                        ),
                                        onTap: on ? () => tapped++ : null,
                                      ).responsive(),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Surface(
                              Column(
                                children: [
                                  ListTile(
                                    title: const Text('Single'),
                                    onTap: () => tapped++,
                                  ).responsive(),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            orbitActions(c, const [
                              OrbitChoice('r', 'Rename', OrbitGlyph.table),
                              OrbitChoice('c', 'Restore', OrbitGlyph.table),
                              OrbitChoice(
                                'd',
                                'Delete Permanently',
                                OrbitGlyph.trash,
                                danger: true,
                              ),
                            ], choose: (_) => tapped++),
                            const SizedBox(height: 400),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await t.settleOrbit();
          final tag = '$dark-$still';
          await capture(t, key, 'rows-$tag-base');
          for (final title in ['Row 0', 'Row 1', 'Row 2', 'Single']) {
            final finder = find.text(title);
            final label = t.getRect(finder);
            final surface = find.ancestor(
              of: finder,
              matching: find.byType(ListTile),
            );
            final rect = t.getRect(surface);
            expect(rect.height, greaterThanOrEqualTo(48));
            final gesture = await t.startGesture(rect.center);
            await t.pump();
            await t.pump(const Duration(milliseconds: 48));
            expect(t.getRect(finder), label);
            await capture(t, key, 'rows-$tag-$title-in');
            await t.pump(const Duration(milliseconds: 98));
            await capture(t, key, 'rows-$tag-$title-held');
            await gesture.moveBy(const Offset(0, -70));
            await gesture.up();
            await t.settleOrbit();
            expect(tapped, 0);
            final pos = t
                .state<ScrollableState>(find.byType(Scrollable).first)
                .position;
            pos.jumpTo(0);
            await t.settleOrbit();
            expect(t.getRect(finder), label);
          }
          final row = find.text('Row 0');
          await t.tap(row);
          await t.pump();
          expect(tapped, 1);
          await t.pump(const Duration(milliseconds: 31));
          await capture(t, key, 'rows-$tag-quick');
          await t.settleOrbit();
          await capture(t, key, 'rows-$tag-rest');
          final hold = await t.startGesture(t.getCenter(row));
          await t.pump();
          enabled.value = false;
          await t.pump();
          await hold.up();
          await t.settleOrbit();
          expect(tapped, 1);
          enabled.value = true;
          await t.settleOrbit();
          final tapNode = t.getSemantics(row);
          expect(
            tapNode.getSemanticsData().hasAction(ui.SemanticsAction.tap),
            isTrue,
          );
          tapNode.owner!.performAction(tapNode.id, ui.SemanticsAction.tap);
          await t.settleOrbit();
          expect(tapped, 2);
          final last = find.text('Delete Permanently');
          await t.ensureVisible(last);
          await t.settleOrbit();
          expect(last.hitTestable(), findsOneWidget);
          await capture(t, key, 'rows-$tag-long');
          await t.tap(last);
          await t.settleOrbit();
          expect(tapped, 3);
          await t.pumpWidget(const SizedBox());
        },
      );
    }
  }
}
