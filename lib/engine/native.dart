@DefaultAsset('package:sqlite3/src/ffi/libsqlite3.g.dart')
library;

import 'dart:ffi';
import 'package:ffi/ffi.dart';
import 'package:sqlite3/sqlite3.dart';

typedef _Auth =
    Int Function(
      Pointer<Void>,
      Int,
      Pointer<Utf8>,
      Pointer<Utf8>,
      Pointer<Utf8>,
      Pointer<Utf8>,
    );
typedef _Progress = Int Function(Pointer<Void>);
@Native<
  Int Function(Pointer<Void>, Pointer<NativeFunction<_Auth>>, Pointer<Void>)
>(symbol: 'sqlite3_set_authorizer')
external int _authorize(
  Pointer<Void> db,
  Pointer<NativeFunction<_Auth>> callback,
  Pointer<Void> context,
);
@Native<
  Void Function(
    Pointer<Void>,
    Int,
    Pointer<NativeFunction<_Progress>>,
    Pointer<Void>,
  )
>(symbol: 'sqlite3_progress_handler')
external void _progress(
  Pointer<Void> db,
  int step,
  Pointer<NativeFunction<_Progress>> callback,
  Pointer<Void> context,
);
@Native<Int Function(Pointer<Void>, Int, Int)>(symbol: 'sqlite3_limit')
external int _limit(Pointer<Void> db, int category, int value);
@Native<Int Function(Pointer<Void>, Pointer<Utf8>)>(
  symbol: 'sqlite3_db_readonly',
)
external int _readonly(Pointer<Void> db, Pointer<Utf8> schema);

void configure(Database db, {bool writable = true}) {
  if (sqlite3.version.versionNumber != 3055000) {
    throw StateError('SQLite build mismatch');
  }
  if (writable && _readonly(db.handle.cast<Void>(), nullptr) != 0) {
    throw StateError('Read-only storage. Keep the file and journal together.');
  }
  db.config.setIntConfig(1010, 1); // SQLITE_DBCONFIG_DEFENSIVE
  db.config.setIntConfig(1017, 0); // SQLITE_DBCONFIG_TRUSTED_SCHEMA
  db.config.doubleQuotedStringLiterals = false;
  db.execute(
    'PRAGMA foreign_keys=ON; PRAGMA busy_timeout=750; PRAGMA temp_store=MEMORY;',
  );
  if (db.select('PRAGMA foreign_keys').single.values.first != 1) {
    throw StateError('Foreign keys unavailable');
  }
  if (writable) db.execute('PRAGMA max_page_count=2048');
  // length, SQL length, columns, expression depth, compound SELECT, VM ops,
  // function args, attached files, LIKE pattern, parameters, trigger depth.
  const limits = [131072, 32768, 64, 40, 8, 50000, 24, 0, 256, 128, 8];
  for (var i = 0; i < limits.length; i++) {
    _limit(db.handle.cast<Void>(), i, limits[i]);
  }
}

typedef Authorize =
    bool Function(int code, String object, String field, String schema);
String _text(Pointer<Utf8> p) =>
    p == nullptr ? '' : p.toDartString().toLowerCase();

/// Both callbacks run synchronously on the connection's owning isolate.
/// The caller keeps the cancellation byte alive until the worker exits.
T guarded<T>(Database db, Authorize allowed, int flag, T Function() body) {
  final watch = Stopwatch()..start();
  final stop = Pointer<Uint8>.fromAddress(flag);
  final auth = NativeCallable<_Auth>.isolateLocal((
    Pointer<Void> ctx,
    int code,
    Pointer<Utf8> a,
    Pointer<Utf8> b,
    Pointer<Utf8> schema,
    Pointer<Utf8> source,
  ) {
    return source == nullptr && allowed(code, _text(a), _text(b), _text(schema))
        ? 0
        : 1;
  }, exceptionalReturn: 1);
  final progress = NativeCallable<_Progress>.isolateLocal(
    (Pointer<Void> ctx) =>
        watch.elapsedMilliseconds > 4000 || (flag != 0 && stop.value != 0)
        ? 1
        : 0,
    exceptionalReturn: 1,
  );
  try {
    if (_authorize(db.handle.cast<Void>(), auth.nativeFunction, nullptr) != 0) {
      throw StateError('No authorizer');
    }
    _progress(db.handle.cast<Void>(), 1000, progress.nativeFunction, nullptr);
    return body();
  } finally {
    _progress(db.handle.cast<Void>(), 0, nullptr, nullptr);
    _authorize(db.handle.cast<Void>(), nullptr, nullptr);
    progress.close();
    auth.close();
  }
}

// VACUUM INTO uses one internal attachment. Restore the limit before student SQL.
void checkpointInto(Database db, String path) {
  _limit(db.handle.cast<Void>(), 7, 1);
  try {
    db.execute('VACUUM INTO ?', [path]);
  } finally {
    _limit(db.handle.cast<Void>(), 7, 0);
  }
}
