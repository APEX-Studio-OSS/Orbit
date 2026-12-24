import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/settings/notices.dart';
import 'package:orbit/ui/controls.dart';
import 'package:orbit/ui/settings_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final entries = <OrbitNotice>[];
  final expected = <String, Set<String>>{};
  setUpAll(() async {
    final raw = utf8.decode(
      gzip.decode(
        File(Platform.environment['BUNDLE_NOTICES']!).readAsBytesSync(),
      ),
    );
    for (final item in raw.split('\n${'-' * 80}\n')) {
      final split = item.indexOf('\n\n');
      expect(split, greaterThan(0));
      final names = item.substring(0, split).split('\n');
      final exact = item.substring(split + 2);
      entries.add(
        OrbitNotice.fromRegistry(LicenseEntryWithLineBreaks(names, exact)),
      );
      for (final name in names) {
        (expected[name] ??= {}).add(exact);
      }
    }
    await for (final v in platformNotices()) {
      final item = OrbitNotice.fromRegistry(v);
      entries.add(item);
      for (final name in item.packages) {
        (expected[name] ??= {}).add(item.text);
      }
    }
    final locks = jsonDecode(
      File('assets/notices/versions.json').readAsStringSync(),
    );
    for (final name in [
      ...locks['native'].keys,
      'Dart SDK',
      'SQLite Core',
      'sqlite3',
      'Material Icons',
      'Roboto',
    ]) {
      expect(expected[name], isNotEmpty, reason: name);
    }
    expect(expected.length, greaterThan(50));
    debugPrint(
      'PACKAGES ${expected.length}, BINDINGS ${expected.values.fold<int>(0, (n, v) => n + v.length)}',
    );
  });
  testWidgets(
    'B23 every bundled and platform notice opens with its complete original body and package',
    (t) async {
      t.view.physicalSize = const Size(850, 1150);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: theme(Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => showOrbitLicenses(
                  c,
                  load: () => Stream.fromIterable(entries),
                ),
                child: const Text('Licenses'),
              ),
            ),
          ),
        ),
      );
      Future<void> hit(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      debugPrint('APP READY');
      await hit(find.text('Licenses'));
      debugPrint('INDEX LOADED');
      expect(find.byType(TextField), findsNothing);
      final ordered = expected.keys.toList()
        ..sort((a, b) {
          final n = a.toLowerCase().compareTo(b.toLowerCase());
          return n == 0 ? a.compareTo(b) : n;
        });
      final list = t.widget<SettingsPage>(find.byType(SettingsPage));
      expect(list.title, 'Open Source Licenses');
      expect(
        list.children.map((w) => w.key),
        ordered.map((key) => ValueKey(('package', key))),
      );
      Finder scrollable() => find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      String tokens(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();
      for (final key in ordered) {
        final row = find.byKey(ValueKey(('package', key)));
        if (row.evaluate().isEmpty) {
          await t.scrollUntilVisible(row, 320, scrollable: scrollable());
        }
        await t.ensureVisible(row);
        await t.pumpAndSettle();
        final before = t.state<ScrollableState>(scrollable()).position.pixels;
        expect(row.hitTestable(), findsOneWidget);
        await hit(row);
        final bodies = expected[key]!.toList();
        final page = t.widget<SettingsPage>(find.byType(SettingsPage));
        expect(page.title, 'License Details');
        expect(
          ((page.children.first as SingleChildScrollView).child
                  as SelectableText)
              .data,
          key,
        );
        expect(find.text('Open'), findsNothing);
        final contents = page.children.whereType<Container>().toList();
        expect(contents.length, bodies.length);
        for (final (i, body) in bodies.indexed) {
          final text = (contents[i].child! as Column).children
              .whereType<SelectableText>()
              .single;
          expect(text.data, noticeProse(body), reason: key);
          expect(tokens(text.data!), tokens(body), reason: key);
        }
        await hit(find.byTooltip('Back'));
        expect(
          t.state<ScrollableState>(scrollable()).position.pixels,
          closeTo(before, .01),
          reason: key,
        );
        debugPrint(
          'BOUND $key bodies=${bodies.length} chars=${bodies.join().length} offset=$before',
        );
      }
      await t.pumpWidget(const SizedBox.shrink());
    },
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
