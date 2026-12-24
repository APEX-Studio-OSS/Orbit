import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';

void main() {
  test(
    'A17 C06 isolate canaries through failure, recovery, close and deletion',
    () {
      final dir = Directory.systemTemp.createTempSync('orbit-canaries-');
      var db = Store(dir.path);
      addTearDown(() {
        db.close();
        dir.deleteSync(recursive: true);
      });
      final arrow = db.create('Arrow');
      final ground = db.create('Ground', select: false);
      final chat = uid();
      db.chatId = chat;
      final token = uid();
      final data = 'row$token';
      final blocked = 'failed$token';
      final draft = 'query$token';
      final bytes = File('assets/identity/light.png').readAsBytesSync();
      final avatar = base64Encode([...bytes, ...utf8.encode('image$token')]);
      final marker = avatar.substring(avatar.length - 28);
      String normalized(String path) => path.replaceAll('\\', '/');
      final path = normalized(db.path(arrow));
      final other = normalized(db.path(ground));
      void reopen() {
        db.close();
        db = Store(dir.path)..chatId = chat;
      }

      List<String> matching(String marker) {
        return dir
            .listSync(recursive: true, followLinks: false)
            .whereType<File>()
            .where((p) => latin1.decode(p.readAsBytesSync()).contains(marker))
            .map((p) => normalized(p.path))
            .toList();
      }

      void trace(String stage) {
        for (final item in {
          'row': data,
          'failed': blocked,
          'draft': draft,
          'photo': marker,
        }.entries) {
          final hits = matching(item.value);
          final zones = hits
              .map(
                (p) => p == path
                    ? 'Arrow'
                    : p == other
                    ? 'Ground'
                    : p.endsWith('.checkpoint')
                    ? 'checkpoint'
                    : p.endsWith('-wal')
                    ? 'WAL'
                    : p.endsWith('-journal')
                    ? 'journal'
                    : p.endsWith('/catalog.db')
                    ? 'catalog'
                    : 'private file',
              )
              .toList();
          expect(hits, isNot(contains(other)));
          expect(
            hits.where(
              (p) =>
                  p.endsWith('.staging') ||
                  p.endsWith('.tmp') ||
                  p.endsWith('.png'),
            ),
            isEmpty,
          );
          // Only counts and file classes enter the test output.
          debugPrint('CANARY $stage ${item.key} $zones');
        }
      }

      void apply(String sql) =>
          db.apply(db.submit(arrow, Statement(sql)) as Review);
      apply('CREATE TABLE Notes(ID INTEGER PRIMARY KEY,Note TEXT)');
      apply("INSERT INTO Notes VALUES(1,'$data')");
      db.state(arrow, {'draft': "SELECT '$draft';", 'draftTarget': arrow});
      db.prefer('avatar', avatar);
      expect(
        () => db.create(
          'Interrupted',
          select: false,
          load: (d) {
            d.execute('CREATE TABLE TempRecords(V TEXT)');
            d.execute('INSERT INTO TempRecords VALUES(?)', [blocked]);
            throw StateError('Synthetic import interruption');
          },
        ),
        throwsStateError,
      );
      expect(matching(blocked), isEmpty);
      trace('failure');
      final plan =
          db.submit(arrow, Statement('ALTER TABLE Notes RENAME TO Prepared'))
              as Review;
      expect(
        () => db.apply(
          plan,
          afterCommit: () =>
              throw StateError('Synthetic acknowledgment interruption'),
        ),
        throwsStateError,
      );
      expect(db.inventory().unresolved, isTrue);
      trace('pending');
      reopen();
      db.home(reopen: true);
      db.withDb(arrow, (d) {
        expect(d.select('SELECT Note FROM Prepared').single['Note'], data);
        db.retireCheckpoint(d, arrow);
        expect(d.select('PRAGMA integrity_check').single.values.single, 'ok');
      });
      expect(db.inventory().unresolved, isFalse);
      expect(db.preference('avatar'), avatar);
      trace('recovered');
      // A new chat supplies the unsent text. A submitted command may consume a
      // prior draft, so explicitly checkpoint this one before the second start.
      final second = uid();
      db.chatId = second;
      db.state(arrow, {'draft': "SELECT '$draft';", 'draftTarget': arrow});
      reopen();
      expect(db.chatState(second)['draft'], "SELECT '$draft';");
      db.deleteChat(second, db.chatScope(second)['stamp']);
      db.prefer('avatar', '');
      db.deleteChat(chat, db.chatScope(chat)['stamp']);
      reopen();
      expect(db.preference('avatar'), '');
      expect(jsonEncode(db.chatState(second)), isNot(contains(draft)));
      expect(jsonEncode(db.chatState(chat)), isNot(contains(draft)));
      expect(
        db.withDb(
          arrow,
          (d) => d.select('SELECT Note FROM Prepared').single['Note'],
        ),
        data,
      );
      expect(matching(blocked), isEmpty);
      trace('logically-deleted');
      debugPrint(
        'CATALOG secure_delete=${db.cat.select("PRAGMA secure_delete").single.values.single} free=${db.cat.select("PRAGMA freelist_count").single.values.single}',
      );
      for (final row in db.cat.select(
        "SELECT name FROM sqlite_schema WHERE type = 'table'",
      )) {
        final values = jsonEncode(
          db.cat
              .select('SELECT * FROM "${row['name']}"')
              .map((r) => Map.of(r))
              .toList(),
        );
        expect(
          values.contains(marker),
          isFalse,
          reason: 'Live portrait in ${row['name']}',
        );
        expect(
          values.contains(draft),
          isFalse,
          reason: 'Live draft in ${row['name']}',
        );
      }
      expect(matching(data), contains(path));
      expect(
        matching(marker),
        isEmpty,
        reason: 'Removed portrait bytes in private files',
      );
      expect(
        matching(draft),
        isEmpty,
        reason: 'Deleted SQL draft remains in private files',
      );
    },
  );
}
