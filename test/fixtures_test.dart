import 'support/school.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/engine/execution.dart';

void main() {
  final seed = File('test/fixtures/school.sql').readAsStringSync();
  final cases =
      jsonDecode(
            File('test/fixtures/orbit-sql.json').readAsStringSync(),
          )['cases']
          as List;
  registerCases(seed, cases);
}

void registerCases(String seed, List cases) {
  for (final c in cases) {
    test(c['id'], () {
      final dir = Directory.systemTemp.createTempSync();
      final store = Store(dir.path);
      addTearDown(() {
        store.close();
        dir.deleteSync(recursive: true);
      });
      final pid = school(store, seed);
      for (final sql in c['setup']) {
        store.apply(store.submit(pid, Statement(sql)) as Review);
      }
      final String query = c['query'];
      if (c['sqliteErrorFamily'] == 'SQLITE_CONSTRAINT') {
        expect(
          () => store.submit(pid, Statement(query)),
          throwsA(
            isA<Problem>().having((p) => (p.code ?? 0) & 255, 'constraint', 19),
          ),
        );
      } else {
        final grid = (store.submit(pid, Statement(query)) as Attempt).result!;
        expect(grid.columns, c['columns']);
        expect(jsonEncode(grid.rows), jsonEncode(c['rows']));
      }
      final after = store.withDb(
        pid,
        (db) => read(db, Statement(c['after'] ?? query)),
      );
      expect(jsonEncode(after.rows), jsonEncode(c['expected'] ?? c['rows']));
    });
  }
}
