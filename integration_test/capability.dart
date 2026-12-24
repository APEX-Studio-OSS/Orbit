import 'dart:io';
import 'dart:isolate';
import 'package:ffi/ffi.dart';
import 'dart:ffi';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:orbit/engine/native.dart';
import 'package:sqlite3/sqlite3.dart';

int interrupt(int flag) {
  final db = sqlite3.openInMemory();
  try {
    configure(db);
    db.execute(
      "CREATE TABLE t(n); INSERT INTO t VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10)",
    );
    guarded(
      db,
      (c, a, b, d) => true,
      flag,
      () => db.select(
        'SELECT sum(a.n) FROM t a,t b,t c,t d,t e,t f,t g,t h,t i,t j',
      ),
    );
    return -1;
  } on SqliteException catch (e) {
    return e.resultCode;
  } finally {
    db.close();
  }
}

Future<int> runInterrupt(int addr) => Isolate.run(() => interrupt(addr));
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Android SQLite authorization, FK, existing-only, snapshot and active interrupt',
    () async {
      final dir = Directory.systemTemp.createTempSync();
      final path = '${dir.path}/proof.db';
      expect(
        () => sqlite3.open(path, mode: OpenMode.readWrite),
        throwsA(isA<SqliteException>()),
      );
      final db = sqlite3.open(path);
      configure(db);
      db.execute(
        'create table t(id integer primary key);insert into t values(1)',
      );
      expect(
        () => guarded(
          db,
          (c, a, b, s) => c != 20,
          0,
          () => db.select('select id from t'),
        ),
        throwsA(isA<SqliteException>().having((e) => e.resultCode, 'auth', 23)),
      );
      final snapshot = sqlite3.copyIntoMemory(db);
      db.execute('delete from t');
      expect(snapshot.select('select * from t').length, 1);
      snapshot.close();
      db.close();
      final byte = calloc<Uint8>();
      final addr = byte.address;
      final start = Stopwatch()..start();
      final job = runInterrupt(addr);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      byte.value = 1;
      expect(await job, 9);
      expect(start.elapsedMilliseconds, lessThan(3000));
      calloc.free(byte);
      dir.deleteSync(recursive: true);
    },
  );
}
