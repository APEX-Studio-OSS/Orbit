import 'dart:io';
import 'dart:convert';
import '../domain/commands.dart';
import '../domain/composer.dart';
import '../domain/edit_session.dart';
import '../domain/design.dart';
import '../domain/table_blueprint.dart' show sqliteDesignKey;
import '../domain/draft_history.dart';
import 'reset.dart';
import 'package:sqlite3/sqlite3.dart';
import '../domain/models.dart';
import '../engine/native.dart';
import '../engine/execution.dart';
import '../engine/schema.dart';

part 'migration.dart';
part 'chats.dart';
part 'chat_actions.dart';
part 'design_receipts.dart';
part 'history_rebase.dart';
part 'private_copies.dart';
part 'storage.dart';

void verifyChain(Database db, String pid) {
  final current = revision(db, pid);
  const unknown = Problem(
    'Unverified write. No changes will be replayed. $preservation',
  );

  final definitions = db.select(
    "SELECT name,sql FROM sqlite_schema WHERE type='table' "
    "AND name IN ('_orbit_identity','_orbit_receipts') ORDER BY name",
  );
  if (definitions.length != 2 ||
      definitions[0]['sql'] !=
          'CREATE TABLE _orbit_identity(id TEXT PRIMARY KEY, rev INTEGER NOT NULL)' ||
      definitions[1]['sql'] !=
          'CREATE TABLE _orbit_receipts(id TEXT PRIMARY KEY,rev INTEGER UNIQUE,signature TEXT NOT NULL)' ||
      db.select('SELECT id FROM _orbit_identity LIMIT 2').length != 1) {
    throw unknown;
  }
  // Validate the whole receipt chain before confirming either outcome.
  // UNIQUE alone permits NULLs and non-integer revision values in SQLite.
  final chain = db.select("""
        SELECT count(*) AS n, min(rev) AS lo, max(rev) AS hi,
          count(DISTINCT rev) AS revisions,
          count(*) FILTER (WHERE typeof(rev) != 'integer' OR id IS NULL
            OR length(signature) != 64 OR signature GLOB '*[^0-9a-f]*') AS bad
        FROM _orbit_receipts
      """).single;
  if (chain['n'] != current ||
      chain['revisions'] != current ||
      chain['bad'] != 0 ||
      (current > 0 && (chain['lo'] != 1 || chain['hi'] != current))) {
    throw unknown;
  }
  validate(db);
}

const preservation =
    'Keep Orbit installed and preserve its local data. Do not retry an uncertain change.';
Problem failure(Object error) {
  if (error is Problem) return error;
  if (error is SqliteException) {
    final code = error.extendedResultCode;
    return Problem(switch (error.resultCode) {
      5 || 6 => 'The database is busy. Wait and retry.',
      8 when code == 776 =>
        'Read-only recovery. Keep the file and journal together. $preservation',
      8 => 'Read-only storage ($code). $preservation',
      9 => 'Stopped. Try a smaller query.',
      13 =>
        'Storage write failed. Review workspace limits and available device storage.',
      19 =>
        'Constraint failed. Check keys, required values and ranges. ${error.message}',
      23 => 'This action is outside the practice workspace.',
      1 => '${error.message}. Check names and SQLite syntax.',
      _ => 'Storage error ($code). $preservation',
    }, code);
  }
  if (error is FileSystemException &&
      const {28, 112}.contains(error.osError?.errorCode)) {
    return const Problem(
      'Device storage is full. Make space on the device before retrying.',
      13,
    );
  }
  if (error is ArgumentError ||
      error is FormatException ||
      error is RangeError) {
    return const Problem('Check the statement, parameters or file format.');
  }
  return const Problem('Unable to verify this operation. $preservation');
}

T transaction<T>(Database db, T Function() body) {
  db.execute('BEGIN IMMEDIATE');
  try {
    final result = body();
    db.execute('COMMIT');
    return result;
  } catch (error) {
    if (!db.autocommit) {
      db.execute('ROLLBACK');
    }
    if (error is SqliteException && error.resultCode == 13) {
      throw storageFailure(db);
    }
    rethrow;
  }
}

Database openCatalog(String root, {void Function()? beforePublish}) {
  Directory(root).createSync(recursive: true);
  final reset = LocalReset(root);
  final recoveringReset = reset.marker.existsSync();
  reset.resume();
  final path = '$root/catalog.db';
  final existing = File(path).existsSync();
  if (existing && File(path).lengthSync() == 0) {
    throw const Problem('Catalog damaged. $preservation');
  }
  if (!File(path).existsSync() &&
      Directory(root).listSync().any(
        (f) =>
            f.path.endsWith('.sqlite') ||
            f.path.endsWith('-journal') ||
            f.path.endsWith('-wal') ||
            f.path.endsWith('-shm') ||
            f.path.endsWith('.checkpoint') ||
            f.path.endsWith('.staging') ||
            f.path.endsWith('.removed'),
      )) {
    throw const Problem('Catalog missing. $preservation');
  }
  final db = sqlite3.open(
    path,
    mode: File(path).existsSync()
        ? OpenMode.readWrite
        : OpenMode.readWriteCreate,
  );
  try {
    // Draft edits and portrait replacements can free overflow pages before
    // the user deletes a chat. Clear those bytes as the catalog releases them.
    db.execute(
      'PRAGMA secure_delete=ON; PRAGMA foreign_keys=ON; '
      'PRAGMA busy_timeout=2500; PRAGMA max_page_count=32768;',
    );
    final version = db.userVersion;
    if (version == 0 && existing) {
      throw const Problem('Catalog damaged. $preservation');
    }
    if (version == 0) {
      transaction(db, () {
        if (db.userVersion != 0) return;
        db.execute('''
 CREATE TABLE project(id TEXT PRIMARY KEY,name TEXT UNIQUE COLLATE NOCASE,archived INTEGER DEFAULT 0, recent INTEGER, state TEXT DEFAULT '{}', school INTEGER);
 CREATE TABLE attempt(id TEXT PRIMARY KEY,pid TEXT REFERENCES project ON DELETE CASCADE,sql TEXT,outcome TEXT,day TEXT,sample INTEGER DEFAULT 0,saved INTEGER DEFAULT 0,pending TEXT);
 CREATE INDEX by_project ON attempt(pid);
 CREATE TABLE preference(name TEXT PRIMARY KEY,value TEXT);
 PRAGMA user_version=1;
 ''');
        // Only the transaction that initializes a genuinely new catalog can
        // reserve a target. Upgrades and empty project lists never infer one.
        if (!existing && !recoveringReset) {
          db.execute("INSERT INTO preference VALUES('firstTarget',?)", [uid()]);
        }
      });
    }
    if (db.userVersion == 1) {
      transaction(db, () {
        if (db.userVersion != 1) return;
        db.execute('''
ALTER TABLE attempt ADD COLUMN base_rev INTEGER;
ALTER TABLE attempt ADD COLUMN rolled_back INTEGER NOT NULL DEFAULT 0;
CREATE TABLE file_job(pid TEXT PRIMARY KEY, work TEXT NOT NULL, revision INTEGER NOT NULL);
INSERT OR IGNORE INTO preference(name,value)
  SELECT 'migratedProject',value FROM preference WHERE name='active';
PRAGMA user_version=2;
''');
      });
    }
    if (db.userVersion == 2) {
      migrateChats(db, root, beforePublish: beforePublish);
    }
    if (db.userVersion != 3) {
      throw const Problem('A newer version of Orbit is required.');
    }
    return db;
  } catch (_) {
    db.close();
    rethrow;
  }
}

class Catalog {
  final Database cat;
  final String root;
  Catalog(this.root) : cat = openCatalog(root);

  /// Deterministic interruption boundary for the isolated recovery driver.
  void Function(String boundary)? onFileBoundary;
  // Process-loss instrumentation. Production never registers this observer.
  void Function()? beforeWorkspaceCommit;
  void close() => cat.close();
  String path(String id) => studentPath(root, id);
  String? chatId;
  Database open(String id) {
    final file = path(id);
    if (!File(file).existsSync() || File(file).lengthSync() == 0) {
      throw const Problem('Database missing. $preservation');
    }
    final db = sqlite3.open(file, mode: OpenMode.readWrite);
    try {
      configure(db);
      revision(db, id);
      return db;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  String? preference(String key) => cat.select(
    'SELECT value FROM preference WHERE name=?',
    [key],
  ).firstOrNull?['value'];
  void prefer(String key, String value) => cat.execute(
    'INSERT OR REPLACE INTO preference VALUES(?,?)',
    [key, value],
  );
  List<Json> projects() => [
    for (final p in cat.select(
      'SELECT * FROM project ORDER BY recent DESC,rowid DESC',
    ))
      {
        ...p,
        'bytes': File(path(p['id'])).existsSync()
            ? File(path(p['id'])).lengthSync()
            : -1,
      },
  ];
  String? get proposal {
    final id = preference('firstTarget');
    if (id == null) return null;
    if (preference('active') != null ||
        cat
            .select(
              "SELECT 1 FROM project UNION ALL SELECT 1 FROM file_job LIMIT 1",
            )
            .isNotEmpty ||
        cat.select(
          'SELECT 1 FROM attempt WHERE pid<>? OR pending IS NOT NULL LIMIT 1',
          [id],
        ).isNotEmpty ||
        File(path(id)).existsSync()) {
      throw const Problem('The initial database needs recovery. $preservation');
    }
    return id;
  }

  void activate(String id) {
    cat.execute('UPDATE project SET recent=? WHERE id=? AND archived=0', [
      DateTime.now().microsecondsSinceEpoch,
      id,
    ]);
    if (cat.updatedRows != 1) {
      throw const Problem('Restore the database first.');
    }
    prefer('active', id);
  }

  void unique(String name, [String? except]) {
    String normalize(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[\s\p{Cf}]', unicode: true), '');
    if (projects().any(
      (p) => p['id'] != except && normalize(p['name']) == normalize(name),
    )) {
      throw const Problem('This name is already in use. Choose another.');
    }
  }

  bool _sidecars(File file) => [
    '-journal',
    '-shm',
    '-wal',
  ].any((suffix) => File('${file.path}$suffix').existsSync());

  void _verifyFile(File file, String pid, [int? expected]) {
    if (!file.existsSync() || _sidecars(file)) {
      throw const Problem(preservation);
    }
    final db = sqlite3.open(file.path, mode: OpenMode.readOnly);
    try {
      configure(db, writable: false);
      final actual = revision(db, pid);
      if (expected != null && actual != expected) {
        throw const Problem(preservation);
      }
      validate(db);
    } finally {
      db.close();
    }
  }

  // Intents and catalog changes commit together. Resume only known, verified
  // files. Arbitrary leftovers must never be matched by filename alone.
  void finishFileJob(String pid) {
    transaction(cat, () {
      final job = cat.select('SELECT * FROM file_job WHERE pid=?', [
        pid,
      ]).firstOrNull;
      if (job == null) return;
      final live = File(path(pid));
      final stagingId = preference('staging:$pid');
      final stage = File(
        '${stagingId == null ? live.path : path(stagingId)}.staging',
      );
      final listed = cat.select('SELECT id FROM project WHERE id=?', [
        pid,
      ]).isNotEmpty;
      if (job['work'] == 'publish' && listed) {
        if (stage.existsSync() == live.existsSync() ||
            _sidecars(live) ||
            _sidecars(stage)) {
          throw const Problem(preservation);
        }
        _verifyFile(stage.existsSync() ? stage : live, pid, job['revision']);
        if (stage.existsSync()) {
          onFileBoundary?.call('publication');
          stage.renameSync(live.path);
          onFileBoundary?.call('renamed');
        }
        // The file must have been published before success can enter history.
        final creation = preference('creation:$pid');
        if (creation != null) {
          final Json entry = jsonDecode(creation);
          final previous = chatId;
          try {
            chatId = entry['owner'];
            record(
              entry['pid'],
              Attempt(
                entry['id'],
                entry['sql'],
                kind: 'createDatabase',
                summary: 'Created ${entry['name']}',
              ),
            );
            settleDesign(entry['id'], entry['pid'], true);
          } finally {
            chatId = previous;
          }
        }
        cat.execute('DELETE FROM preference WHERE name IN (?,?)', [
          'staging:$pid',
          'creation:$pid',
        ]);
      } else if (job['work'] == 'remove' && !listed) {
        final backup = File('$root/$pid.checkpoint');
        if (stage.existsSync() || _sidecars(live) || _sidecars(backup)) {
          throw const Problem(preservation);
        }
        if (live.existsSync()) _verifyFile(live, pid, job['revision']);
        if (backup.existsSync()) _verifyFile(backup, pid);
        if (live.existsSync()) {
          live.deleteSync();
          onFileBoundary?.call('removed');
        }
        if (backup.existsSync()) backup.deleteSync();
        if (live.existsSync() ||
            backup.existsSync() ||
            _sidecars(live) ||
            _sidecars(backup)) {
          throw const Problem(preservation);
        }
      } else {
        throw const Problem(preservation);
      }
      cat.execute('DELETE FROM file_job WHERE pid=?', [pid]);
    });
  }

  void manage(String id, String operation, [String? name]) {
    switch (operation) {
      case 'rename':
        final n = projectName(name!);
        transaction(cat, () {
          unique(n, id);
          cat.execute('UPDATE project SET name=? WHERE id=?', [n, id]);
          if (cat.updatedRows != 1) {
            throw const Problem('This database is unavailable.');
          }
        });
      case 'delete' || 'deleteAll':
        if (cat.select(
          'SELECT 1 FROM attempt WHERE pid=? AND pending IS NOT NULL UNION ALL SELECT 1 FROM file_job WHERE pid=?',
          [id, id],
        ).isNotEmpty) {
          throw const Problem(
            'Resolve the pending operation before deleting this database.',
          );
        }
        if (cat.select('SELECT 1 FROM project WHERE id=? AND archived=1', [
          id,
        ]).isEmpty) {
          throw const Problem('Archive this database before deleting.');
        }
        final db = open(id);
        late int rev;
        try {
          recover(db, id);
          rev = revision(db, id);
          validate(db);
        } finally {
          db.close();
        }
        if (_sidecars(File(path(id)))) throw const Problem(preservation);
        transaction(cat, () {
          final scope = privateScope(id);
          if (name != null && scope['stamp'] != name) throw staleChatScope;
          if (operation == 'deleteAll') _eraseCopies(id, scope);
          cat.execute('DELETE FROM project WHERE id=? AND archived=1', [id]);
          if (cat.updatedRows != 1) throw const Problem(preservation);
          cat.execute("INSERT INTO file_job VALUES(?,'remove',?)", [id, rev]);
        });
        finishFileJob(id);
      case 'archive' || 'restore':
        transaction(cat, () {
          final row = cat.select(
            'SELECT name, archived FROM project WHERE id=?',
            [id],
          ).firstOrNull;
          if (row == null ||
              row['archived'] != (operation == 'archive' ? 0 : 1)) {
            throw const Problem('The database changed. Refresh the list.');
          }
          if (operation == 'restore') unique(row['name'], id);
          if (cat.select(
            'SELECT 1 FROM attempt WHERE pid=? AND pending IS NOT NULL UNION ALL SELECT 1 FROM file_job WHERE pid=?',
            [id, id],
          ).isNotEmpty) {
            throw const Problem(
              'Resolve the pending operation before moving this database.',
            );
          }
          cat.execute('UPDATE project SET archived=? WHERE id=?', [
            operation == 'archive' ? 1 : 0,
            id,
          ]);
        });
      default:
        throw const Problem('Unknown management action.');
    }
  }

  void record(
    String pid,
    Attempt a, {
    String? pending,
    int? baseRevision,
    bool counts = true,
  }) {
    final info = cat.select('SELECT name FROM project WHERE id=?', [
      pid,
    ]).firstOrNull;
    if (info == null && proposal != pid) throw const Problem(preservation);
    void write() {
      if (chatId != null) touchChat(chatId!, pid);
      if (pending == null) {
        cat.execute('UPDATE project SET recent=? WHERE id=?', [
          DateTime.now().microsecondsSinceEpoch,
          pid,
        ]);
      }
      cat.execute(
        'INSERT INTO attempt(id,pid,sql,outcome,day,sample,pending,base_rev,chat_id,db_name,counts) VALUES(?,?,?,?,?,?,?,?,?,?,?)',
        [
          a.id,
          pid,
          a.sql,
          a.encode(),
          dateKey(DateTime.now()),
          a.sample ? 1 : 0,
          pending,
          baseRevision,
          chatId,
          info?['name'] ?? 'SQL',
          counts ? 1 : 0,
        ],
      );
    }

    if (cat.autocommit) {
      transaction(cat, write);
    } else {
      write();
    }
  }

  List<Attempt> history(
    String pid, {
    int offset = 0,
    String search = '',
    bool saved = false,
  }) => [
    for (final row in cat.select(
      "SELECT * FROM attempt WHERE ${chatId == null ? 'pid' : 'chat_id'}=? AND pending IS NULL AND instr(lower(sql),lower(?))>0 AND saved>=? ORDER BY rowid DESC LIMIT 20 OFFSET ?",
      [chatId ?? pid, search, saved ? 1 : 0, offset],
    ))
      Attempt.read(row),
  ];
  void recover(Database db, String pid) {
    const lookup =
        'SELECT id,pending,base_rev,sql,outcome FROM attempt '
        'WHERE pid=? AND pending IS NOT NULL';
    if (cat.select(lookup, [pid]).isEmpty) return;
    // This lock excludes an in-flight writer, including the gap between its
    // catalog insert and SQLite COMMIT. Re-read pending records under the lock.
    transaction(db, () {
      final current = revision(db, pid);
      final pending = cat.select(lookup, [pid]);
      if (pending.length > 1) {
        throw const Problem('Unverified write. $preservation');
      }
      if (pending.isEmpty) return;
      const unknown = Problem(
        'Unverified write. No changes will be replayed. $preservation',
      );
      verifyChain(db, pid);
      final row = pending.single;
      final int? base = row['base_rev'];
      final receipt = db.select(
        'SELECT rev,signature FROM _orbit_receipts WHERE id=?',
        [row['id']],
      ).firstOrNull;
      if (receipt != null) {
        if (receipt['signature'] != row['pending'] ||
            receipt['rev'] != current ||
            (base != null && receipt['rev'] != base + 1)) {
          throw unknown;
        }
        transaction(cat, () {
          settleDesign(row['id'], pid, true);
          cat.execute('UPDATE project SET recent=? WHERE id=?', [
            DateTime.now().microsecondsSinceEpoch,
            pid,
          ]);
          cat.execute(
            'UPDATE attempt SET pending=NULL WHERE id=? AND pending=?',
            [row['id'], row['pending']],
          );
        });
        return;
      }
      if (base == null ||
          current != base ||
          base < 0 ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(row['pending'])) {
        throw unknown;
      }

      final previous = Attempt.read({...row, 'saved': 0, 'sample': 0});
      final interrupted = Attempt(
        row['id'],
        row['sql'],
        kind: previous.kind,
        error: 'Interrupted before commit. No changes were applied.',
      );
      transaction(cat, () {
        settleDesign(row['id'], pid, false);
        cat.execute(
          'UPDATE attempt SET pending=NULL,rolled_back=1,outcome=? '
          'WHERE id=? AND pending=? AND base_rev=?',
          [interrupted.encode(), row['id'], row['pending'], base],
        );
      });
    });
  }
}
