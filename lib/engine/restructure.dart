part of 'execution.dart';

/// Supported table rewrites use an explicitly constructed replacement. No
/// arbitrary student SQL, implicit CAST, or editable script enters this path.
({String definition, String rows}) _restructure(
  Database db,
  Relation t,
  Json op,
  List<Json> details,
  int stop,
  int revision,
) {
  final tables = schema(db);
  final reason = structureBarrier(t, tables);
  if (reason != null) throw Problem(reason);
  if (t.name.trim() != t.name || t.fields.any((f) => f.name.trim() != f.name)) {
    throw const Problem(
      'A stored name contains outer spaces. Orbit will keep its spelling intact.',
    );
  }
  final fields = columnsOf(op);
  EditRejected blocked(
    String message,
    Json? field, {
    SqliteException? cause,
    RecoveryAction action = RecoveryAction.changeValue,
  }) {
    final String? id = field?['id'];
    return EditRejected(
      message,
      (
        selection: (table: t.name, row: null, field: id),
        reason: message,
        action: action,
      ),
      cause?.extendedResultCode,
      op['id'],
      revision,
      [?id],
      op['kind'],
      cause?.message,
    );
  }

  final original = fieldModels(t);
  final sources = <String>{};
  final definitions = <String>[];
  if (fields.isEmpty) throw const Problem('Keep at least one column.');
  if (fields.length > 32) throw const Problem('Use up to 32 columns.');
  for (final f in fields) {
    final String? source = f['source'];
    if (source != null &&
        (!sources.add(source) || !t.fields.any((old) => old.name == source))) {
      throw expired;
    }
    final Json? ref = f['ref'];
    if (ref != null) {
      final match = tables
          .where(
            (r) => sqliteDesignKey(r.name) == sqliteDesignKey(ref['table']),
          )
          .firstOrNull;
      final key = match?.fields
          .where(
            (k) => sqliteDesignKey(k.name) == sqliteDesignKey(ref['field']),
          )
          .firstOrNull;
      if (match == null ||
          match.name == t.name ||
          key == null ||
          !key.unique ||
          !sameAffinity(key.type, f['type'])) {
        throw Problem(
          '${f["name"]} needs a matching primary or unique key on another table.',
        );
      }
      f['ref'] = {'table': match.name, 'field': key.name};
    }
    if (source == null &&
        f['primary'] == true &&
        f['type'] != 'INTEGER' &&
        t.count > 0) {
      throw const Problem(
        'A new primary key needs a whole number for every existing row. Choose Add ID or a populated column.',
      );
    }
  }
  final definition = blueprint(op, stored: t).createSql(
    identifier: identifier,
    occupiedNames: const [],
    canReference: (parent, type) => matchesKey(tables, parent, type),
    maxColumns: 32,
  );
  final id = identifier(t.name);
  const stage = '"_orbit_rebuild"';
  final target = definition.replaceFirst(
    'CREATE TABLE $id (',
    'CREATE TABLE $stage (',
  );
  if (target == definition) throw expired;
  final rowid = ['rowid', 'oid', '_rowid_']
      .where(
        (n) =>
            !t.fields.any((f) => sqliteDesignKey(f.name) == n) &&
            !fields.any((f) => sqliteDesignKey(f['name']) == n),
      )
      .firstOrNull;
  if (rowid == null) {
    throw const Problem(
      'A hidden row identity would be lost. Keep one rowid alias available.',
    );
  }
  final alias = fields
      .where((f) => f['primary'] == true && f['type'] == 'INTEGER')
      .firstOrNull;
  if (alias == null) definitions.add(rowid);
  for (final field in fields) {
    definitions.add(identifier(field['name']));
  }
  final projection = definitions.join(', ');
  final sample = <String, String>{};
  final expected = _HashSink();
  final stream = sha256.startChunkedConversion(expected);
  db.execute(target);
  // Confirm SQLite read exactly the requested declarations, including
  // no declared type. Do this before copying or replacing any stored row.
  final actualFields = db.select('PRAGMA table_xinfo($stage)');
  if (actualFields.length != fields.length ||
      fields.indexed.any((item) {
        final (index, field) = item;
        final info = actualFields[index];
        return info['name'] != field['name'] ||
            info['type'] != field['type'] ||
            (info['notnull'] == 1) != (field['required'] == true) ||
            (info['pk'] != 0) != (field['primary'] == true);
      })) {
    throw const Problem(
      'SQLite cannot preserve these declarations. Keep the original columns.',
    );
  }
  final insert = db.prepare(
    'INSERT INTO $stage ($projection) VALUES (${List.filled(definitions.length, '?').join(', ')})',
  );
  final rows = db.prepare(
    'SELECT $rowid AS "_orbit_original_id",* FROM $id ORDER BY $rowid',
  );
  var count = 0;
  try {
    final cursor = rows.selectCursor();
    while (cursor.moveNext()) {
      if (stop != 0 && Pointer<Uint8>.fromAddress(stop).value != 0) {
        throw const Problem('Stopped.', 9);
      }
      final row = cursor.current;
      final int identity = row.values.first as int;
      final values = <Object?>[if (alias == null) identity];
      for (final f in fields) {
        final String? source = f['source'];
        final old = source == null ? null : cell(row[source]);
        final before = source == null ? '' : t.getField(source).type;
        final Object? next = source == null
            ? (identical(f, alias) ? identity : null)
            : convertValue(old, before, f['type']);
        if (identical(f, alias) && next != identity) {
          throw Problem(
            'Making ${f["name"]} an INTEGER primary key would renumber stored rows. Choose Required and Unique instead.',
          );
        }
        final existingKey = source != null && t.getField(source).key;
        if (next == null &&
            (f['required'] == true || f['primary'] == true && !existingKey)) {
          throw blocked(
            '${f["name"]} has a missing value. Fill each row before requiring this column.',
            f,
            action: f['required'] == true
                ? RecoveryAction.reviewRequired
                : RecoveryAction.changeValue,
          );
        }
        if (next != null && (source == null || before != f['type'])) {
          sample.putIfAbsent(
            f['id'],
            () => source == null
                ? 'First ID · $next'
                : '${literal(old)} → ${literal(next)}',
          );
        }
        values.add(next);
      }
      try {
        insert.execute(values);
      } on SqliteException catch (e) {
        if (e.resultCode == 19) {
          final code = e.extendedResultCode;
          if (code == 787) {
            final links = fields.where((f) => f['ref'] != null);
            throw blocked(
              'A linked value has no matching parent. Choose a matching record first.',
              links.length == 1 ? links.single : null,
              cause: e,
            );
          }
          if (code == 1555 || code == 2067) {
            final column = fields
                .where(
                  (f) =>
                      e.message ==
                      'UNIQUE constraint failed: _orbit_rebuild.${f["name"]}',
                )
                .firstOrNull;
            throw blocked(
              column == null
                  ? 'A repeated value conflicts with the new key.'
                  : '${column["name"]} contains repeated values. Make them unique first.',
              column,
              cause: e,
            );
          }
          throw blocked(
            'A database constraint prevents this change.',
            null,
            cause: e,
          );
        }
        rethrow;
      }
      stream.add(utf8.encode('${jsonEncode(values)}\n'));
      count++;
    }
  } finally {
    insert.close();
    rows.close();
    stream.close();
  }
  if (count != t.count) throw expired;
  final actual = _HashSink();
  final compare = sha256.startChunkedConversion(actual);
  final check = db.prepare('SELECT $projection FROM $stage ORDER BY $rowid');
  try {
    final cursor = check.selectCursor();
    while (cursor.moveNext()) {
      compare.add(
        utf8.encode(
          '${jsonEncode(cursor.current.values.map(cell).toList())}\n',
        ),
      );
    }
  } finally {
    check.close();
    compare.close();
  }
  if (expected.result.toString() != actual.result.toString()) {
    throw const Problem(
      'SQLite would change the value or precision of a stored cell. Keep the original type.',
    );
  }
  if (db.select('PRAGMA foreign_key_check($stage)').isNotEmpty ||
      db.select('PRAGMA integrity_check(1)').single.values.first != 'ok') {
    throw const Problem(
      'The replacement could not preserve every row and link.',
    );
  }
  for (final old in original.where((o) => !sources.contains(o['source']))) {
    details.add({
      'title': 'Delete ${old["name"]}',
      'text':
          'Remove this column and its values from ${amount(count, "row")}. ${ruleText(old)}',
      'danger': true,
    });
  }
  for (final f in fields) {
    final previous = original
        .where((v) => v['name'] == f['source'])
        .firstOrNull;
    final changes = <String>[];
    if (previous == null) {
      changes.add('${f["type"]} · ${ruleText(f)}');
      if (identical(f, alias)) {
        changes.add(
          'Fill ${amount(count, "existing row")} using their current SQLite row IDs.',
        );
      }
    } else {
      if (previous['name'] != f['name']) {
        changes.add('${previous["name"]} → ${f["name"]}');
      }
      if (previous['type'] != f['type']) {
        changes.add('${previous["type"]} → ${f["type"]}');
      }
      if (ruleText(previous) != ruleText(f)) {
        changes.add('${ruleText(previous)} → ${ruleText(f)}');
      }
    }
    if (changes.isNotEmpty) {
      details.add({
        'title': '${previous == null ? "Add" : "Edit"} ${f["name"]}',
        'text': [...changes, ?sample[f['id']]].join('\n'),
      });
    }
  }
  if (details.isEmpty) throw const Problem('No structure changes to save.');
  db.execute('DROP TABLE $id');
  db.execute('ALTER TABLE $stage RENAME TO $id');
  validate(db);
  return (definition: definition, rows: actual.result.toString());
}

String ruleText(Json field) {
  final result = [
    if (field['primary'] == true) 'Primary key',
    if (field['unique'] == true) 'Unique',
    if (field['required'] == true) 'Required',
    if (field['ref'] != null)
      'References ${field['ref']['table']}.${field['ref']['field']}',
  ];
  return result.isEmpty ? 'Optional' : result.join(' · ');
}

/// A chooser suggestion is informative only. The replacement itself checks
/// all values under the same lock as publication.
List<Json> keyCandidates(Database db, String pid, Json request, int stop) {
  final t = _currentTable(db, pid, request);
  final table = identifier(t.name);
  return [
    for (final f in t.fields)
      Policy(
        'SELECT count(*), count(${identifier(f.name)}), count(DISTINCT ${identifier(f.name)}) FROM $table',
      ).run(db, stop, (stmt) {
        final values = stmt.select().single.values.toList();
        return <String, dynamic>{
          'field': f.name,
          'reason': values[0] != values[1]
              ? 'Some rows have no value'
              : values[1] != values[2]
              ? 'Some values repeat'
              : null,
        };
      }),
  ];
}

Relation _currentTable(Database db, String pid, Json request) {
  if (revision(db, pid) != request['revision'] ||
      designSchema(db) != request['schema']) {
    throw expired;
  }
  return _table(schema(db), request['table']);
}

Json conversionExample(Database db, String pid, Json request) {
  final t = _currentTable(db, pid, request);
  final f = t.getField(request['field']);
  final name = identifier(f.name);
  final row = db
      .select(
        'SELECT $name FROM ${identifier(t.name)} WHERE $name IS NOT NULL LIMIT 1',
      )
      .firstOrNull;
  if (row == null) {
    return {'text': 'No stored non-null values in ${amount(t.count, "row")}.'};
  }
  final old = cell(row.values.single);
  final next = convertValue(old, f.type, request['type']);
  return {
    'text':
        '${literal(old)} → ${literal(next)}\nSave will check all ${amount(t.count, "row")}.',
  };
}
