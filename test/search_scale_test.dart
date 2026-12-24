import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';

void main() {
  for (final size in [100, 1000, 5000]) {
    test(
      'A16 ordered oracle for $size chats with four queries and uneven tails',
      () {
        final root = Directory.systemTemp.createTempSync('orbit-query-');
        final db = Store(root.path);
        addTearDown(() {
          db.close();
          root.deleteSync(recursive: true);
        });
        final p = db.create('Arrow');
        final expected = <String, List<String>>{};
        transaction(db.cat, () {
          for (var i = 0; i < size; i++) {
            final id = 'owner$i';
            final title = 'Title $i';
            final parked = i == 9 ? 'parked-নাম' : '';
            final state = {
              'customTitle': title,
              'titleEdited': true,
              'parkedSql': {
                'other': {'draft': parked, 'draftTarget': 'other'},
              },
            };
            db.cat.execute('INSERT INTO chat VALUES(?,?,?,?,?)', [
              id,
              p,
              jsonEncode(state),
              i,
              1,
            ]);
            final values = [
              'SELECT common $i',
              'SELECT $i',
              i == 42 ? 'SELECT বাংলা' : 'SELECT 1',
              i == 5 ? 'SELECT ${'x' * 31800} rare' : 'SELECT 2',
            ];
            expected[id] = [title, parked, ...values];
            for (final sql in values) {
              db.cat.execute(
                'INSERT INTO attempt(id,pid,sql,chat_id,day) VALUES(?,?,?,?,?)',
                [uid(), p, sql, id, '2026-01-01'],
              );
            }
            db.cat.execute(
              'INSERT INTO attempt(id,pid,sql,chat_id,sample) VALUES(?,?,?,?,1)',
              [uid(), p, 'hidden', id],
            );
          }
        });
        for (final term in [
          'missing',
          'rare',
          'COMMON',
          'বাংলা',
          'Title 2',
          'নাম',
          'hidden',
        ]) {
          final oracle = expected.keys
              .toList()
              .reversed
              .where(
                (id) => expected[id]!.any(
                  (v) => v.toLowerCase().contains(term.toLowerCase()),
                ),
              )
              .toList();
          final m = SearchRead(), clock = Stopwatch()..start();
          final found = <String>[];
          Json? after;
          do {
            final page = db.recent(
              search: term,
              offset: found.length,
              after: after,
              metrics: m,
            );
            for (final item in page) {
              expect(item['target'], p);
              found.add(item['id']);
            }
            if (page.length < 40) break;
            after = page.last;
          } while (true);
          clock.stop();
          expect(found, oracle);
          if (term == 'missing') {
            expect(m.queries, lessThanOrEqualTo(2 + (size / 40).ceil()));
          }
          // Aggregate measurements only. No SQL, titles or database identities.
          // ignore: avoid_print
          print(
            'search chats=$size scenario=${['missing', 'rare', 'COMMON', 'বাংলা', 'Title 2', 'নাম', 'hidden'].indexOf(term)} statements=${m.queries} fields=${m.rows} bytes=${m.bytes} peakRss=${ProcessInfo.maxRss} elapsedUs=${clock.elapsedMicroseconds}',
          );
        }
        expect(
          () => db.recent(search: 'missing', cancelled: () => true),
          throwsA(isA<Problem>()),
        );
        db.cat.execute("UPDATE chat SET state=? WHERE id='owner1'", [
          jsonEncode({'customTitle': 'fresh'}),
        ]);
        expect(db.recent(search: 'fresh').single['id'], 'owner1');
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }
  test(
    'A16 pagination and space of 1000 small versus large immutable snapshots',
    () {
      final lengths = <int>[];
      for (final size in [16, 16384]) {
        final root = Directory.systemTemp.createTempSync('orbit-large-');
        final db = Store(root.path);
        try {
          final p = db.create('Arrow');
          db.chatId = uid();
          transaction(db.cat, () {
            for (var i = 0; i < 1000; i++) {
              db.record(
                p,
                Attempt(
                  uid(),
                  'SELECT $i',
                  result: Grid(
                    ['i', 'v'],
                    [
                      [i, 'x' * size],
                    ],
                  ),
                ),
              );
            }
          });
          for (var i = 0; i < 1000; i += 20) {
            final page = db.history(p, offset: i);
            expect(
              page.map((a) => a.result!.rows.single.first),
              List.generate(20, (j) => 999 - i - j),
            );
          }
          final before = db.inventory().catalog;
          lengths.add(before);
          final m = SearchRead();
          expect(db.recent(search: 'SELECT 999', metrics: m), hasLength(1));
          expect(m.bytes, lessThan(20000));
          final early = SearchRead();
          expect(db.recent(search: 'SELECT 1', metrics: early), hasLength(1));
          expect(early.rows, 3);
          db.deleteChat(db.chatId!, db.chatScope(db.chatId!)['stamp']);
          expect(db.history(p), isEmpty);
          // ignore: avoid_print
          print(
            'history rows=1000 valueBytes=$size catalogBytes=$before afterDelete=${db.inventory().catalog} peakRss=${ProcessInfo.maxRss}',
          );
        } finally {
          db.close();
          root.deleteSync(recursive: true);
        }
      }
      expect(lengths[1], greaterThan(lengths[0]));
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
