import 'package:sqlite3/sqlite3.dart';
import '../domain/models.dart';
import '../domain/design.dart';
import 'policy.dart' show tokens;
import '../domain/table_blueprint.dart';

List<Relation> schema(Database db) {
  final result = <Relation>[];
  if (db
      .select(
        "SELECT 1 FROM sqlite_schema WHERE type='table' AND lower(substr(name,1,6))='_orbit' AND name NOT IN ('_orbit_identity','_orbit_receipts')",
      )
      .isNotEmpty) {
    throw const Problem('Reserved table name.');
  }
  for (final row in db.select(
    "SELECT name,sql FROM sqlite_schema WHERE type='table' AND substr(name,1,6)!='_orbit' AND lower(substr(name,1,7))!='sqlite_' ORDER BY rowid",
  )) {
    final String name = row['name'];
    final id = identifier(name);
    final keys = db.select('PRAGMA foreign_key_list($id)');
    final fields = <Field>[];
    final columns = db.select('PRAGMA table_xinfo($id)');
    final indexes = db.select('PRAGMA index_list($id)');
    final singleKey = columns.where((f) => f['pk'] != 0).length == 1;
    final hasKeyIndex = indexes.any((i) => i['origin'] == 'pk');
    final verified = <List<String>>[];
    final explicitUnique = <String>{};
    final binary = !RegExp(
      r'\bCOLLATE\b',
      caseSensitive: false,
    ).hasMatch(row['sql']);
    if (singleKey && !hasKeyIndex && binary) {
      final pk = columns.firstWhere((c) => c['pk'] != 0);
      if ((pk['type'] as String).toUpperCase() == 'INTEGER') {
        verified.add([pk['name']]);
      }
    }
    for (final index in indexes) {
      if (index['unique'] != 1 || index['partial'] != 0) continue;
      final indexName = quote(index['name']);
      final parts = db
          .select('PRAGMA index_xinfo($indexName)')
          .where((p) => p['key'] == 1);
      if (!binary ||
          parts.isEmpty ||
          parts.any(
            (p) =>
                p['cid'] < 0 || p['name'] is! String || p['coll'] != 'BINARY',
          )) {
        continue;
      }
      final names = parts.map((p) => p['name'] as String).toList();
      if (names.toSet().length != names.length) continue;
      if (index['origin'] == 'pk') {
        verified.insert(0, names);
      } else {
        verified.add(names);
        if (names.length == 1) explicitUnique.add(names.single);
      }
    }
    for (final c in columns) {
      identifier(c['name']);
      final refs = keys.where(
        (r) => sqliteDesignKey(r['from']) == sqliteDesignKey(c['name']),
      );
      if (refs.length > 1 ||
          refs.any(
            (r) =>
                r['to'] == null ||
                r['on_delete'] != 'NO ACTION' ||
                r['on_update'] != 'NO ACTION',
          )) {
        throw const Problem(
          'Use one explicit parent key per column with no cascading changes.',
        );
      }
      final fk = refs.firstOrNull;
      fields.add(
        Field(
          c['name'],
          c['type'] as String,
          c['pk'] != 0,
          c['notnull'] != 0,
          fk?['table'],
          fk?['to'],
          generated: (c['hidden'] ?? 0) != 0,
          hasDefault: c['dflt_value'] != null,
          defaultSql: c['dflt_value'] as String?,
          explicitUnique: explicitUnique.contains(c['name']),
          compositeLink:
              fk != null && keys.where((k) => k['id'] == fk['id']).length > 1,
          unique: verified.any((k) => k.length == 1 && k.single == c['name']),
          // INTEGER PRIMARY KEY DESC, composite and non-integer keys have
          // an index rather than being aliases of the rowid.
          autoKey:
              singleKey &&
              !hasKeyIndex &&
              c['pk'] != 0 &&
              (c['type'] as String).toUpperCase() == 'INTEGER',
        ),
      );
    }
    if (fields.length > 32 || result.length >= 32) {
      throw const Problem(
        'Keep each database within 32 tables and 32 columns per table.',
      );
    }
    result.add(
      Relation(
        name,
        row['sql'],
        fields,
        db.select('SELECT count(*) FROM $id').single.values.first as int,
        keys: verified,
        rebuildIssue: _unsupported(db, name, row['sql'], fields, indexes),
      ),
    );
  }
  return result;
}

void validate(Database db) {
  final tables = schema(db);
  for (final t in tables) {
    for (final f in t.fields.where((f) => f.parent != null)) {
      final target = tables
          .where((r) => sqliteDesignKey(r.name) == sqliteDesignKey(f.parent!))
          .firstOrNull;
      if (target == null ||
          !target.fields.any(
            (k) => sqliteDesignKey(k.name) == sqliteDesignKey(f.reference!),
          )) {
        throw const Problem(
          'The referenced table or column is missing. Check the relationship first.',
        );
      }
    }
  }
  if (db.select('PRAGMA foreign_key_check').isNotEmpty) {
    throw const Problem('Some values have no matching parent row.', 19);
  }
  if (db.select('PRAGMA integrity_check(1)').first.values.first != 'ok') {
    throw const Problem(
      'Integrity check failed. The original has been preserved.',
    );
  }
}

/// Only rebuild simple leaf tables. Derive all identifiers from live metadata.
List<String> migration(Database db, List<String> link) {
  final [child, field, parent, key] = link;
  final tables = schema(db);
  final c = tables.firstWhere((t) => t.name == child),
      p = tables.firstWhere((t) => t.name == parent);
  final f = c.getField(field);
  final target = p.getField(key);
  if (!target.unique || !sameAffinity(f.type, target.type)) {
    throw const Problem(
      'Choose a primary or unique key with the same type in this database.',
    );
  }
  if (f.parent != null ||
      child == parent ||
      tables.any(
        (t) => t.fields.any(
          (f) =>
              f.parent != null &&
              sqliteDesignKey(f.parent!) == sqliteDesignKey(child),
        ),
      ) ||
      RegExp(
        r'\b(AUTOINCREMENT|WITHOUT|GENERATED|COLLATE|STRICT|VIRTUAL|STORED)\b|--|/\*',
        caseSensitive: false,
      ).hasMatch(c.sql) ||
      !c.sql.trimRight().endsWith(')') ||
      db.select(
        "SELECT 1 FROM sqlite_schema WHERE type IN ('view','trigger') OR (tbl_name=? AND type='index' AND sql IS NOT NULL)",
        [child],
      ).isNotEmpty ||
      db.select('PRAGMA table_xinfo(${identifier(child)})').length !=
          c.fields.length) {
    throw const Problem(
      'This table has a dependency or schema feature that Orbit cannot safely rebuild. Keep its current links.',
    );
  }
  final hidden = ['rowid', 'oid', '_rowid_']
      .where((n) => !c.fields.any((f) => sqliteDesignKey(f.name) == n))
      .firstOrNull;
  final alias = c.fields.any((f) => f.autoKey);
  if (!alias && hidden == null) {
    throw const Problem('Cannot preserve this table’s row identities.');
  }
  final columns = [
    if (!alias) hidden!,
    ...c.fields.map((f) => identifier(f.name)),
  ].join(', ');
  // Give a concrete reason before attempting the guarded copy.
  final source = identifier(child),
      destination = identifier(parent),
      value = identifier(field),
      targetKey = identifier(key);
  if (db
      .select(
        'SELECT 1 FROM $source AS c WHERE c.$value IS NOT NULL AND NOT EXISTS (SELECT 1 FROM $destination AS p WHERE p.$targetKey=c.$value) LIMIT 1',
      )
      .isNotEmpty) {
    throw Problem(
      'Some $child.$field values have no matching $parent.$key. Correct those rows before linking.',
    );
  }
  final temp = quote('_orbit_rebuild');
  final barrier = structureBarrier(c, tables);
  if (barrier != null) throw Problem(barrier);
  final columnsToKeep = fieldModels(c);
  columnsToKeep.singleWhere((column) => column['source'] == field)['ref'] =
      <String, dynamic>{'table': parent, 'field': key};
  final statement =
      blueprint({'table': child, 'fields': columnsToKeep}, stored: c).createSql(
        identifier: identifier,
        occupiedNames: const [],
        canReference: (parent, type) => matchesKey(tables, parent, type),
        maxColumns: 32,
      );
  final prefix = 'CREATE TABLE $source (';
  if (!statement.startsWith(prefix)) {
    throw const Problem('Keep the original table name.');
  }
  return [
    statement
        .replaceFirst(prefix, 'CREATE TABLE $temp (')
        .replaceFirst(RegExp(r';$'), ''),
    'INSERT INTO $temp ($columns) SELECT $columns FROM ${quote(child)}',
    'DROP TABLE ${quote(child)}',
    'ALTER TABLE $temp RENAME TO ${quote(child)}',
  ];
}

Statement connect(Database db, List<String> link) => Statement(
  '${migration(db, link).join(";\n")};',
  link: List.unmodifiable(link),
);

// Rebuilding is opt-in for schemas whose complete semantics the column
// model can represent. Ordinary SQL and row edits retain the original DDL.
String? _unsupported(
  Database db,
  String name,
  String sql,
  List<Field> fields,
  ResultSet indexes,
) {
  if (fields.any((f) => f.generated)) {
    return 'Generated columns must keep their SQL expressions.';
  }
  if (fields.any((f) => f.compositeLink) ||
      fields.where((f) => f.key).length > 1) {
    return 'This table uses a composite key. Its full constraint must stay together.';
  }
  if (indexes.any((i) => i['origin'] == 'c') ||
      db
          .select(
            "SELECT 1 FROM sqlite_schema WHERE type IN ('view','trigger')",
          )
          .isNotEmpty) {
    return 'A custom index, view or trigger could be affected. Orbit cannot rebuild this table safely.';
  }
  final words = tokens(sql).map((m) => m[0]!.toUpperCase()).toList();
  if (words.isEmpty ||
      words.last != ')' ||
      words.any(
        (v) =>
            v.startsWith('--') ||
            v.startsWith('/*') ||
            const {
              'CHECK',
              'CONSTRAINT',
              'COLLATE',
              'DEFAULT',
              'ON',
              'CONFLICT',
              'DEFERRABLE',
              'AUTOINCREMENT',
              'WITHOUT',
              'GENERATED',
              'STRICT',
              'AS',
              'MATCH',
              'ASC',
              'DESC',
              'VIRTUAL',
              'STORED',
              'NULLS',
            }.contains(v),
      )) {
    return 'This definition has extra rules or defaults. Orbit will keep it intact.';
  }
  if (fields.any((f) => f.type.contains('\u0000'))) {
    return 'A declaration contains an unsupported character.';
  }
  if (db
          .select("SELECT 1 FROM sqlite_schema WHERE name='sqlite_sequence'")
          .isNotEmpty &&
      db.select('SELECT 1 FROM sqlite_sequence WHERE name=?', [
        name,
      ]).isNotEmpty) {
    return 'This table has a saved ID sequence that must be preserved.';
  }
  if (![
    'rowid',
    'oid',
    '_rowid_',
  ].any((k) => !fields.any((f) => sqliteDesignKey(f.name) == k))) {
    return 'Orbit cannot preserve hidden row identities for this table.';
  }
  return null;
}
