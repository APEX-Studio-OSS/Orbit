part of 'execution.dart';

/// Rebuild the whole table intent twice, on the private planning copy and
/// inside BEGIN IMMEDIATE. Every touched row must still match its original.
Review visualReview(
  Database db,
  String pid,
  String? chat,
  String attempt,
  Json draft,
  String subject,
  int stop,
) {
  _context(db, pid, chat, draft);
  final rev = revision(db, pid);
  final pending = operations(duplicate(draft));
  final scope = pending.where((o) => ownerOf(o) == subject).toList();
  if (scope.isEmpty) throw expired;
  if (scope.length > draftLimit) {
    throw const Problem('Save up to 64 changes at once.');
  }
  if (scope.length > 1 &&
      scope.any((o) => o['kind'] == 'create' || o['kind'] == 'drop')) {
    throw const Problem(
      'Keep table creation or deletion separate. Undo the conflicting edits.',
    );
  }
  bool renameTable(Json op) => op['kind'] == 'rename' && op['field'] == null;
  final group = [
    ...scope.where((op) => !isRowOp(op) && !renameTable(op)),
    for (final kind in ['delete', 'update', 'insert'])
      ...scope.where((op) => op['kind'] == kind),
    ...scope.where(renameTable),
  ];
  final first = group.first;
  final String name = first['table'];
  final initial = schema(db);
  final table = initial.where((t) => t.name == name).firstOrNull;
  final schemaChange = group.any((op) => !isRowOp(op));
  final details = <Json>[],
      commands = <Json>[],
      signatures = <String>[],
      rendered = <String>[];
  final losses = <String>[];
  var affected = 0;
  String? definition;
  for (final other in pending.where((o) => !group.contains(o))) {
    for (final field in [other, ...columnsOf(other)]) {
      final Json? ref = field['ref'];
      if (ref == null ||
          sqliteDesignKey(ref['table']) != sqliteDesignKey(name)) {
        continue;
      }
      if (first['kind'] == 'drop' ||
          first['kind'] == 'reshape' &&
              !columnsOf(first).any((f) => f['source'] == ref['field'])) {
        throw const Problem(
          'Another draft links to this key. Finish or remove that link first.',
        );
      }
    }
  }

  final originals = <String, Json>{};
  for (final op in group.where(isRowOp)) {
    if (table == null) throw expired;
    if (op['kind'] == 'insert') continue;
    if (originals.containsKey(op['rid'])) {
      throw const Problem('Keep one edit per original row.');
    }
    originals[op['rid']] = _original(db, table, op);
  }
  final projected = table == null ? <Json>[] : projectedFields(table, group);
  final deleted = group.where((op) => op['kind'] == 'delete').length;
  if (deleted > 0) losses.add('Delete ${amount(deleted, "row")}');
  for (final op in group) {
    if (stop != 0 && Pointer<Uint8>.fromAddress(stop).value != 0) {
      throw const Problem('Stopped.', 9);
    }
    if (op['kind'] == 'reshape') {
      if (table == null) throw expired;
      final fingerprint = schemaFingerprint(db);
      final replacement = _restructure(db, table, op, details, stop, rev);
      definition = replacement.definition;
      affected = table.count;
      for (final old in table.fields) {
        if (!projected.any((c) => c['source'] == old.name)) {
          losses.add(
            'Remove ${old.name} and its values in ${amount(table.count, "row")}',
          );
        }
      }
      signatures.add(
        digest([fingerprint, replacement.rows, schemaFingerprint(db)]),
      );
    } else {
      if (op['kind'] == 'create' &&
          columnsOf(op).any(
            (f) =>
                f['ref'] != null &&
                pending.any(
                  (o) => o['kind'] == 'create' && o['id'] == f['ref']['table'],
                ),
          )) {
        throw const Problem(
          'Create the referenced table first. This draft will keep its link.',
        );
      }
      final mapped = isRowOp(op) && schemaChange
          ? _projectRow(db, table!, projected, op, originals[op['rid']])
          : op;
      final step = _buildStep(db, mapped);
      if (utf8.encode(step.source).length > 32768) {
        throw const Problem('Keep each statement within 32 KiB.');
      }
      late Review item;
      try {
        item = change(
          db,
          pid,
          attempt,
          step,
          stop,
          chat,
          op['kind'] == 'update',
        );
      } on SqliteException catch (e) {
        if (e.resultCode != 19 || !isRowOp(op)) rethrow;
        throw _rowConstraint(e, op, name, rev, projected);
      }
      if (isRowOp(op) && item.affected != 1) {
        throw const Problem('Expected exactly one row. Nothing was saved.');
      }
      if (isRowOp(op)) {
        affected += item.affected;
      } else {
        affected = table?.count ?? 0;
      }
      if (op['kind'] == 'drop') {
        losses.add('Drop the table and all ${amount(affected, "row")}');
      }
      if (op['kind'] == 'link') definition = '${_table(schema(db), name).sql};';
      signatures.add(item.signature);
      commands.add({'sql': step.sql, 'bindings': step.bindings});
      rendered.add(step.source);
    }
    pending.remove(op);
    mapReferences(op, pending);
  }

  final next = <String, dynamic>{
    ...draft,
    'ops': pending,
    'revision': rev + 1,
    'schema': designSchema(db),
    'done': (draft['done'] ?? 0) + group.length,
    'token': digest([draft['token'], group.map((o) => o['id']).toList()]),
  };
  final step =
      group
          .where((o) => o['kind'] == 'rename' && o['field'] == null)
          .firstOrNull ??
      first;
  final sql = definition ?? rendered.join('\n\n');
  final seal = jsonEncode({
    'format': 3,
    'draft': draft,
    'subject': subject,
    'next': next,
    'step': step,
    'commands': commands,
    'losses': losses,
    'definition': definition != null,
    'risk': losses.isNotEmpty,
    'schemaChange': schemaChange,
    'count': group.length,
    'sql': sql,
  });
  final plan = Statement(sql, design: seal);
  final signature = digest([pid, chat, attempt, rev, seal, signatures]);
  return Review(
    attempt,
    pid,
    rev,
    plan,
    signature,
    definition != null
        ? 'Rebuild'
        : group.length > 1
        ? 'Change'
        : switch (first['kind']) {
            'update' => 'Update',
            'insert' => 'Insert into',
            'delete' => 'Delete from',
            'create' => 'Create',
            'drop' => 'Drop',
            _ => 'Alter',
          },
    name,
    affected,
    null,
    null,
    chat,
  );
}

/// Map stable column IDs after a checked schema change. Never substitute an
/// ordinal, a similar name or a row at the old display offset.
Json _projectRow(
  Database db,
  Relation before,
  List<Json> fields,
  Json op,
  Json? original,
) {
  final after = _table(schema(db), before.name);
  String resolve(String id) {
    final field = fields.where((f) => f['id'] == id).firstOrNull;
    if (field == null) {
      throw const Problem(
        'An edited column was removed. Undo one of the edits.',
      );
    }
    return field['name'];
  }

  final next = duplicate(op);
  if (op['patch'] != null) {
    next['patch'] = <String, dynamic>{
      for (final e in Json.from(op['patch']).entries) resolve(e.key): e.value,
    };
  }
  if (op['storage'] != null) {
    next['storage'] = <String, dynamic>{
      for (final e in Json.from(op['storage']).entries) resolve(e.key): e.value,
    };
  }
  if (original == null) return next;
  final key = <String, dynamic>{};
  for (final e in Json.from(op['key']).entries) {
    final to = resolve(e.key);
    key[to] = convertValue(
      e.value,
      before.getField(e.key).type,
      after.getField(to).type,
    );
  }
  if (key.isEmpty ||
      !after.keys.any(
        (k) => k.length == key.length && k.every((c) => key[c] != null),
      )) {
    throw const Problem(
      'Keep the original unique key until these row edits have been saved.',
    );
  }
  final where = key.keys.map((c) => '${identifier(c)} = ?').join(' AND ');
  final rows = Policy(
    'SELECT * FROM ${identifier(after.name)} WHERE $where',
  ).run(db, 0, (stmt) => stmt.select(key.values.toList()));
  if (rows.length != 1) throw expired;
  final row = <String, dynamic>{...rows.single};
  for (final field in fields) {
    final String? from = field['source'];
    if (from == null) continue;
    final to = resolve(from);
    final expected = convertValue(
      original[from],
      before.getField(from).type,
      after.getField(to).type,
    );
    if (row[to] != expected || row[to].runtimeType != expected.runtimeType) {
      throw expired;
    }
  }
  next['key'] = key;
  next['rid'] = _rowDigest(row);
  return next;
}

// Only a SQLite constraint result can implicate a field. Resolve every
// reported name through the projected schema, back to the draft's stable ID.
EditRejected _rowConstraint(
  SqliteException failure,
  Json op,
  String table,
  int revision,
  List<Json> fields,
) {
  final code = failure.extendedResultCode;
  final patch = Json.from(op['patch'] ?? {});
  final deleted = op['kind'] == 'delete';
  final repeated = code == 1555 || code == 2067 || code == 2579;
  final named = <Json>[];
  final text = failure.message;
  final prefix = repeated
      ? 'UNIQUE constraint failed: '
      : 'NOT NULL constraint failed: ';
  if ((repeated || code == 1299) && text.startsWith(prefix)) {
    for (final name in text.substring(prefix.length).split(', ')) {
      final match = fields
          .where((f) => '$table.${f["name"]}' == name)
          .firstOrNull;
      if (match == null) {
        named.clear();
        break;
      }
      named.add(match);
    }
  } else if (code == 787 && !deleted) {
    final links = fields.where((f) => f['ref'] != null);
    if (links.length == 1 &&
        links.first['composite'] != true &&
        patch.containsKey(links.first['id'])) {
      named.add(links.first);
    }
  }
  final ids = named.map((f) => f['id'] as String).toList();
  final single = named.length == 1 ? named.single : null;
  final String? column = single?['id'];
  final value = patch[column]?.toString();
  final String reason;
  if (repeated) {
    if (single != null && value != null) {
      final shown = value.isEmpty ? 'empty text' : value;
      reason = shown.length <= 64
          ? '${single["name"]} $shown is already in use.'
          : 'This ${single["name"]} value is already in use.';
    } else if (named.length > 1) {
      reason =
          'This combination of ${named.map((f) => f['name']).join(', ')} is already in use.';
    } else {
      reason = 'A unique key on this row is already in use.';
    }
  } else {
    reason = switch (code) {
      1299 =>
        single != null
            ? '${single["name"]} is required.'
            : 'This row is missing a required value.',
      787 =>
        deleted
            ? 'A linked row still needs this record.'
            : 'Check the linked record for this row.',
      275 => 'This row does not satisfy the table’s CHECK constraint.',
      3091 => 'This row contains a value of the wrong storage type.',
      _ =>
        'A database constraint prevented this change. The draft is still here.',
    };
  }
  return EditRejected(
    reason,
    (
      selection: (
        table: table,
        row: (op['rid'] ?? op['id']) as String?,
        field:
            !deleted &&
                column != null &&
                (code == 1299 || patch.containsKey(column))
            ? column
            : null,
      ),
      action: deleted ? RecoveryAction.undoDelete : RecoveryAction.changeValue,
      reason: reason,
    ),
    code,
    op['id'],
    revision,
    ids,
    op['kind'],
    text,
  );
}
