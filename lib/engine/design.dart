part of 'execution.dart';

String designSchema(Database db) => digest(
  db
      .select(
        "SELECT type,name,tbl_name,sql FROM sqlite_schema ORDER BY type,name",
      )
      .map((r) => r.values.toList())
      .toList(),
);

const expired = Problem(
  'The database or design changed. Reopen Design and check the pending edits.',
);
Relation _table(List<Relation> all, String name) =>
    all.firstWhere((t) => t.name == name, orElse: () => throw expired);

/// A page offset never grants permission to write. Only key values and a
/// typed fingerprint travel into a sparse edit, never a displayed excerpt.
List<Json> designPage(Database db, String pid, Json args, [int stop = 0]) {
  if (revision(db, pid) != args['revision'] ||
      designSchema(db) != args['schema']) {
    throw expired;
  }
  final t = _table(schema(db), args['table']);
  final target = editTarget(t);
  final order = ['rowid', 'oid', '_rowid_']
      .where((n) => !t.fields.any((f) => sqliteDesignKey(f.name) == n))
      .firstOrNull;
  final sort =
      order != null &&
          !RegExp(r'\bWITHOUT\s+ROWID\b', caseSensitive: false).hasMatch(t.sql)
      ? order
      : t.fields.map((f) => identifier(f.name)).join(', ');
  final query = Policy(
    'SELECT * FROM ${identifier(t.name)} ORDER BY $sort LIMIT ? OFFSET ?',
  );
  return query.run(db, stop, (stmt) {
    final rows = stmt.select([pageSize, (args['page'] as int) * pageSize]);
    return rows.map<Json>((r) {
      final data = <String, dynamic>{...r};
      String? why;
      final key = target.keyFor(data);
      final blocked = <String, String>{};
      final rid = _rowDigest(data);
      for (final entry in data.entries.toList()) {
        final v = entry.value;
        if (v is Uint8List ||
            v is double && !v.isFinite ||
            v is String && v.contains('\u0000')) {
          data[entry.key] = v is Uint8List
              ? 'Binary · ${v.length} bytes'
              : v.toString().replaceAll('\u0000', '␀');
          blocked[entry.key] = v is Uint8List
              ? 'Binary data is read only.'
              : 'This value cannot be represented safely as text.';
        }
      }
      if (key == null) {
        why ??=
            'This row needs a complete, non-null primary or unique key. You can still add a row.';
      }
      return {
        'data': data,
        'rid': rid,
        if (blocked.isNotEmpty) 'blocked': blocked,
        'reason': why,
        if (why == null) 'key': {for (final k in key!.columns) k: data[k]},
      };
    }).toList();
  });
}

// Opaque values participate in the identity and preview signature. Never
// substitute their UI placeholders into a predicate or a bound assignment.
Object? _fingerprintValue(Object? value) {
  if (value is Uint8List) return {'binary': sha256.convert(value).toString()};
  if (value is double && !value.isFinite) {
    return {'nonFinite': value.toString()};
  }
  return value;
}

String _rowDigest(Json data) => digest({
  for (final entry in data.entries) entry.key: _fingerprintValue(entry.value),
});

Json _original(Database db, Relation t, Json op) {
  final Json key = op['key'];
  final eligible = t.keys.any(
    (k) => k.length == key.length && k.every((name) => key[name] != null),
  );
  if (!eligible || key.isEmpty) throw expired;
  final predicate = key.keys
      .map((name) => '${identifier(name)} = ?')
      .join(' AND ');
  final rows = Policy(
    'SELECT * FROM ${identifier(t.name)} WHERE $predicate',
  ).run(db, 0, (stmt) => stmt.select(key.values.toList()));
  if (rows.length != 1 ||
      _rowDigest(<String, dynamic>{...rows.single}) != op['rid']) {
    throw const Problem(
      'The original row changed. Discard this edit and reload the row.',
    );
  }
  return {...rows.single};
}

Statement _buildStep(Database db, Json op) {
  final all = schema(db);
  final String name = op['table'];
  final table = identifier(name);
  final names = db
      .select('SELECT name FROM sqlite_schema')
      .map((r) => r['name'] as String);
  if (op['kind'] == 'create') {
    if (all.length >= 32) {
      throw const DesignIssue('Use up to 32 tables per database.');
    }
    return Statement(
      blueprint(op).createSql(
        identifier: identifier,
        occupiedNames: names,
        canReference: (parent, type) => matchesKey(all, parent, type),
        maxColumns: 32,
      ),
    );
  }
  final t = _table(all, name);
  switch (op['kind']) {
    case 'rename':
      final String? field = op['field'];
      final String next = (op['name'] as String).trim();
      final occupied = field == null ? names : t.fields.map((f) => f.name);
      if (occupied.any(
        (n) =>
            n != (field ?? name) && sqliteDesignKey(n) == sqliteDesignKey(next),
      )) {
        throw DesignIssue('“$next” is already in use. Choose another name.');
      }
      final subject = field == null
          ? ''
          : 'COLUMN ${identifier(t.getField(field).name)} ';
      return Statement(
        'ALTER TABLE $table RENAME ${subject}TO ${identifier(next)};',
      );
    case 'add':
      final field = columnsOf(op).single;
      if (t.fields.length >= 32) {
        throw const DesignIssue('Use up to 32 columns.');
      }
      final String column = (field['name'] as String).trim();
      if (t.fields.any(
        (f) => sqliteDesignKey(f.name) == sqliteDesignKey(column),
      )) {
        throw DesignIssue(
          '“$column” already names a column. Choose another name.',
        );
      }
      if (field['required'] == true && t.count != 0) {
        throw const DesignIssue(
          'Add an optional column to a table that already has rows.',
        );
      }
      return Statement(
        'ALTER TABLE $table ADD COLUMN ${identifier(column)} ${affinity(field['type']).sql}${field['required'] == true ? ' NOT NULL' : ''};',
      );
    case 'drop':
      return Statement('DROP TABLE $table;');
    case 'link':
      final Json ref = op['ref'];
      return connect(db, [name, op['field'], ref['table'], ref['field']]);
    case 'insert':
    case 'update':
    case 'delete':
      final target = editTarget(t);
      final original = op['kind'] == 'insert' ? null : _original(db, t, op);
      if (op['kind'] == 'delete') {
        final key = target.keyFor(original!);
        if (key == null) throw expired;
        final where = key.columns
            .map((k) => '${identifier(k)} = ?')
            .join(' AND ');
        return Statement(
          'DELETE FROM $table WHERE $where;',
          bindings: [
            [for (final k in key.columns) original[k]],
          ],
        );
      }
      final Json patch = op['patch'];
      if (original == null) {
        for (final field in t.fields.where((f) => f.key && !f.autoKey)) {
          if (patch[field.name] == null) {
            throw DesignIssue('Enter a primary key for ${field.name}.');
          }
        }
      }
      if (original == null &&
          op['defaults'] == true &&
          patch.isEmpty &&
          supportsDefaults(t)) {
        return Statement('INSERT INTO $table DEFAULT VALUES;');
      }
      final values = {
        for (final e in patch.entries)
          e.key: typedInput(
            t.getField(e.key).type,
            e.value,
            original: original?[e.key],
            storage: op['storage']?[e.key],
          ),
      };
      final mutation = original == null
          ? target.insert(values, identifier: identifier)
          : target.update(original, values, identifier: identifier);
      if (mutation == null) {
        throw const DesignIssue('This row already has those values.');
      }
      return Statement(mutation.sql, bindings: [mutation.arguments]);
    default:
      throw expired;
  }
}

// Existing row identities precede schema edits. Renames happen last, after
// dependents have used their original names. New parents precede children.
Json _next(List<Json> pending, List<Relation> tables) {
  for (final kind in [
    'delete',
    'update',
    'create',
    'add',
    'insert',
    'link',
    'rename',
    'drop',
  ]) {
    for (final op in pending.where((o) => o['kind'] == kind)) {
      if (kind == 'insert' || kind == 'delete' || kind == 'drop') {
        bool depends(String a, String b) =>
            a != b &&
            tables.any(
              (t) =>
                  t.name == a &&
                  t.fields.any(
                    (f) =>
                        f.parent != null &&
                        sqliteDesignKey(f.parent!) == sqliteDesignKey(b),
                  ),
            );
        if (pending.any(
          (other) =>
              other['kind'] == kind &&
              (kind == 'insert'
                  ? depends(op['table'], other['table'])
                  : depends(other['table'], op['table'])),
        )) {
          continue;
        }
      }
      if (columnsOf(
        op,
      ).any((c) => pending.any((p) => p['id'] == c['ref']?['table']))) {
        continue;
      }
      if (kind == 'rename' &&
          op['field'] == null &&
          pending.any(
            (p) =>
                p['kind'] == 'rename' &&
                p['table'] == op['table'] &&
                p['field'] != null,
          )) {
        continue;
      }
      return op;
    }
  }
  throw const DesignIssue('Resolve the circular relationship before saving.');
}

void _context(Database db, String pid, String? chat, Json draft) {
  if (chat == null ||
      draft['chat'] != chat ||
      draft['pid'] != pid ||
      draft['schema'] != designSchema(db) ||
      draft['revision'] != revision(db, pid) ||
      draft['token'] == null) {
    throw expired;
  }
}

List<Statement> planDesign(
  Database db,
  String pid,
  String? chat,
  Json draft,
  int stop,
) {
  _context(db, pid, chat, draft);
  final pending = operations(duplicate(draft));
  if (pending.isEmpty || pending.length > draftLimit) {
    throw const DesignIssue('Keep between 1 and 64 pending edits.');
  }
  for (final drop in pending.where((o) => o['kind'] == 'drop')) {
    if (pending.any((o) => o != drop && o['table'] == drop['table'])) {
      throw DesignIssue(
        'Finish or undo the edits to ${drop["table"]} before dropping it.',
      );
    }
  }
  final plans = <Statement>[];
  final copy = sqlite3.copyIntoMemory(db);
  try {
    configure(copy);
    while (pending.isNotEmpty) {
      if (stop != 0 && Pointer<Uint8>.fromAddress(stop).value != 0) {
        throw const Problem('Stopped.', 9);
      }
      final op = _next(pending, schema(copy));
      final step = _buildStep(copy, op);
      if (utf8.encode(step.source).length > 32768) {
        throw const DesignIssue('Keep the rendered statement within 32 KB.');
      }
      change(copy, pid, op['id'], step, stop, chat);
      pending.remove(op);
      if (op['kind'] == 'create') resolveCreated(op, pending);
      if (plans.isEmpty) {
        final next = <String, dynamic>{
          ...draft,
          'ops': pending,
          'revision': draft['revision'] + 1,
          'done': (draft['done'] ?? 0) + 1,
          'token': digest([draft['token'], op['id']]),
          'schema': designSchema(copy),
        };
        final seal = jsonEncode({'draft': draft, 'next': next, 'step': op});
        plans.add(
          Statement(
            step.sql,
            bindings: step.bindings,
            link: step.link,
            design: seal,
          ),
        );
      } else {
        plans.add(step);
      }
    }
    return List.unmodifiable(plans);
  } finally {
    copy.close();
  }
}

/// Rebuild from live metadata even on the locked pass. A pasted preview
/// cannot produce this typed guard or the protected link authority.
void _guardDesign(Database db, String pid, String? chat, Statement plan) {
  final Json seal = jsonDecode(plan.design!);
  final Json draft = seal['draft'];
  _context(db, pid, chat, draft);
  final op = _next(operations(draft), schema(db));
  if (digest(op) != digest(seal['step'])) throw expired;
  final fresh = _buildStep(db, op);
  if (fresh.sql != plan.sql ||
      digest([fresh.bindings, fresh.link]) !=
          digest([plan.bindings, plan.link])) {
    throw expired;
  }
}
