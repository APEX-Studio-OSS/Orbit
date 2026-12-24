import 'support/settle.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/progress/portrait.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'R12 two distinct decoded thumbnails, replacement, bad data and removal, reduced=$reduced',
      (t) async {
        final a = base64Encode(
          File('assets/identity/light.png').readAsBytesSync(),
        );
        final b = base64Encode(
          File('assets/identity/dark.png').readAsBytesSync(),
        );
        final portrait = find.byType(ProfilePhoto);
        final layers = find.descendant(
          of: portrait,
          matching: find.byType(Opacity),
        );
        List<double> alpha() =>
            t.widgetList<Opacity>(layers).map((o) => o.opacity).toList();
        Iterable<MemoryImage> images() => t
            .widgetList<Image>(
              find.descendant(of: portrait, matching: find.byType(Image)),
            )
            .map((i) => i.image)
            .whereType<MemoryImage>();
        Future<void> show(String data) async {
          await t.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: Center(child: ProfilePhoto(60, data)),
              ),
            ),
          );
        }

        Future<void> ready(String data) async {
          for (var i = 0; i < 80; i++) {
            if (images().isNotEmpty &&
                base64Encode(images().last.bytes) == data) {
              return;
            }
            await t.runAsync(
              () async =>
                  Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await t.pump();
          }
          fail('Image was never decoded');
        }

        await show(a);
        await ready(a);
        await t.settleOrbit();
        final first = images().single;
        await show(a);
        await t.pump(const Duration(milliseconds: 55));
        expect(images().single, same(first));
        expect(alpha(), [1.0]);
        await show('invalid*');
        await t.settleOrbit();
        expect(images().single, same(first));
        await show(b);
        expect(images().first, same(first));
        await ready(b);
        await t.pump(const Duration(milliseconds: 55));
        debugPrint('replace reduced=$reduced layers=${alpha()}');
        if (!reduced) {
          expect(alpha().first, 1);
          expect(alpha().last, inExclusiveRange(0, 1));
          expect(images().first, same(first));
        } else {
          expect(alpha(), [1.0]);
        }
        await t.settleOrbit();
        expect(base64Encode(images().single.bytes), b);
        await show('');
        await t.pump(const Duration(milliseconds: 55));
        debugPrint('remove reduced=$reduced layers=${alpha()}');
        if (!reduced) {
          expect(alpha().first, 1);
          expect(alpha().last, inExclusiveRange(0, 1));
        }
        await t.settleOrbit();
        expect(images(), isEmpty);
        expect(alpha(), [1.0]);
        expect(t.takeException(), isNull);
      },
    );
  }
}
