import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';
import '../domain/design.dart';
import '../domain/edit_session.dart';
import '../domain/table_blueprint.dart';
import 'native.dart';
import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';
import '../domain/models.dart';
import 'schema.dart';
import 'policy.dart';

part 'design.dart';
part 'visual_review.dart';
part 'restructure.dart';

String digest(Object? value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();
int revision(Database db, String id) {
  final rows = db.select('SELECT id,rev FROM _orbit_identity LIMIT 2');
  if (rows.length != 1 ||
      rows.single['id'] != id ||
      rows.single['rev'] is! int ||
      rows.single['rev'] < 0) {
    throw const Problem(
      'Identity mismatch. Keep the original database and its journal together.',
    );
  }
  return rows.single['rev'];
}

Grid read(Database db, Statement plan, [int stop = 0]) {
  final policy = Policy(plan.sql);
  if (!policy.read) throw const Problem('Only read queries are allowed here.');
  return policy.run(db, stop, (stmt) => preview(stmt, plan.bindings.single));
}

Grid _sample(Database db, String table) {
  final stmt = db.prepare('SELECT * FROM ${identifier(table)}');
  try {
    return preview(stmt, [], 5);
  } finally {
    stmt.close();
  }
}

// Stream all affected values into a fingerprint. The small extra sample is
// part of the existing signature format, never the source of an impact count.
class _Affected {
  _Affected(this.scalarUpdate);
  final bool scalarUpdate;

  final hashes = <String>[];
  final rows = <Cells>[];
  void add(Cells row) {
    if (hashes.length >= 50000) {
      throw const Problem(
        'Use a narrower filter. One change can affect up to 50,000 rows.',
      );
    }
    if (scalarUpdate) {
      hashes.add(digest(row.map(_fingerprintValue).toList()));
      if (rows.length < 5) {
        rows.add([
          for (final value in row)
            if (value is Uint8List)
              'Binary · ${value.length} bytes'
            else if (value is String)
              value.replaceAll('\u0000', '␀')
            else if (value is double && !value.isFinite)
              value.toString()
            else
              cell(value),
        ]);
      }
      return;
    }
    final values = row.map(cell).toList();
    hashes.add(digest(values));
    if (rows.length < 5) rows.add(values);
  }

  Grid grid(List<String> columns) =>
      Grid(columns, rows, hashes.length > rows.length);
}

/// Hash schema and typed contents on both passes. The digest covers all rows.
String schemaFingerprint(Database db) {
  final sink = _HashSink();
  final stream = sha256.startChunkedConversion(sink);
  void put(Object value) => stream.add(utf8.encode('${jsonEncode(value)}\n'));
  for (final t in schema(db)) {
    put([t.name, t.sql, t.count]);
    final statement = db.prepare('SELECT * FROM ${identifier(t.name)}');
    try {
      final rows = statement.selectCursor();
      while (rows.moveNext()) {
        put(rows.current.values.map(cell).toList());
      }
    } finally {
      statement.close();
    }
  }
  stream.close();
  return sink.result.toString();
}

class _HashSink implements Sink<Digest> {
  late Digest result;
  @override
  void add(Digest data) => result = data;
  @override
  void close() {}
}

Review change(
  Database db,
  String project,
  String id,
  Statement plan, [
  int stop = 0,
  String? chat,
  bool scalarUpdate = false,
]) {
  final rev = revision(db, project);
  if (plan.grouped) {
    final seal = plan.visual!;
    final result = visualReview(
      db,
      project,
      chat,
      id,
      seal['draft'],
      seal['subject'],
      stop,
    );
    if (result.plan.source != plan.source ||
        result.plan.design != plan.design) {
      throw expired;
    }
    return result;
  }
  if (plan.design != null) _guardDesign(db, project, chat, plan);
  final link = plan.link;
  final policy = link == null ? Policy(plan.sql) : null;
  final verb = policy?.verb ?? 'link';
  final table = policy?.table ?? link!.first;
  final name = identifier(table);
  final beforeSchema = link != null || policy!.ddl
      ? schemaFingerprint(db)
      : null;
  final old = _Affected(scalarUpdate), next = _Affected(scalarUpdate);
  Grid? before, after;
  var affected = 0;
  if (link != null) {
    final steps = migration(db, link);
    if (connect(db, link).sql != plan.sql) {
      throw const Problem('The schema changed. Reopen this link.');
    }
    before = _sample(db, table);
    for (final step in steps) {
      db.execute(step);
    }
    affected =
        db.select('SELECT count(*) FROM $name').first.values.first as int;
    after = _sample(db, table);
  } else if (policy!.ddl) {
    if (verb == 'drop' &&
        schema(db).any(
          (t) => t.fields.any(
            (f) => f.parent?.toLowerCase() == table.toLowerCase(),
          ),
        )) {
      throw const Problem(
        'Another table references this one. Remove dependent relationships before dropping it.',
      );
    }
    if (verb != 'create') {
      before = _sample(db, table);
      affected =
          db.select('SELECT count(*) FROM $name').first.values.first as int;
    }
    final renameIndex = schema(
      db,
    ).indexWhere((t) => t.name.toLowerCase() == table.toLowerCase());
    policy.run(db, stop, (stmt) => stmt.execute());
    if (verb != 'drop') {
      final candidates = schema(db);
      final current = candidates
          .where((t) => t.name.toLowerCase() == table.toLowerCase())
          .firstOrNull;
      // For table renames the ordinal in sqlite_schema is preserved.
      if (current == null &&
          (renameIndex < 0 || renameIndex >= candidates.length)) {
        throw const Problem('Unsupported schema effect.');
      }
      after = _sample(db, (current ?? candidates[renameIndex]).name);
    }
  } else {
    if (verb != 'insert') {
      final filter = plan.sql.substring(policy.where);
      final scan = Policy('SELECT * FROM $name $filter');
      before = scan.run(db, stop, (stmt) {
        final cursor = stmt.selectCursor(
          plan.bindings.single.reversed
              .take(stmt.parameterCount)
              .toList()
              .reversed
              .toList(),
        );
        while (cursor.moveNext()) {
          old.add(cursor.current.values);
        }
        return old.grid(cursor.columnNames);
      });
    }
    // Use the engine's RETURNING values so edits to primary keys are represented.
    final sql = plan.sql.trim().replaceFirst(RegExp(r';$'), '');
    if (hasSqlComment(sql)) {
      throw const Problem('Remove comments from changes before running.');
    }
    final returning = Policy('$sql RETURNING *', generated: true);
    returning.run(db, stop, (stmt) {
      if (plan.bindings.length > 1 && verb != 'insert') {
        throw const Problem('Only inserts may repeat.');
      }
      for (final args in plan.bindings) {
        final cursor = stmt.selectCursor(args);
        while (cursor.moveNext()) {
          next.add(cursor.current.values);
        }
        after = verb == 'delete'
            ? Grid(cursor.columnNames, [])
            : next.grid(cursor.columnNames);
        if (verb == 'insert' && db.updatedRows != 1) {
          throw const Problem('Insert one row at a time.');
        }
        affected += db.updatedRows;
      }
    });
    if (verb != 'insert' && old.hashes.length != affected) {
      throw const Problem('Target set changed. Reopen the latest rows.');
    }
  }
  if (plan.design != null) {
    final Json seal = jsonDecode(plan.design!);
    if (designSchema(db) != seal['next']['schema']) throw expired;
    if (['update', 'delete', 'insert'].contains(verb) && affected != 1) {
      throw const Problem('Expected exactly one row. No change was applied.');
    }
  }
  validate(db);
  final action = switch (verb) {
    'alter' => 'Alter',
    'create' => 'Create',
    'insert' => 'Insert into',
    'delete' => 'Delete from',
    'drop' => 'Drop',
    'update' => 'Update',
    _ => 'Link',
  };
  final hash = digest([
    project,
    chat,
    id,
    rev,
    plan.sql,
    plan.bindings,
    if (plan.design != null) plan.design,
    db
        .select(
          "SELECT name,sql FROM sqlite_schema WHERE type='table' ORDER BY name",
        )
        .map((r) => r.values.toList())
        .toList(),
    ?beforeSchema,
    old.hashes,
    next.hashes,
    affected,
    before,
    after,
  ]);
  return Review(
    id,
    project,
    rev,
    plan,
    hash,
    action,
    table,
    affected,
    before,
    after,
    chat,
  );
}
