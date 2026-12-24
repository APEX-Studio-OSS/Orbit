import 'dart:convert';

import 'models.dart';
import 'row_mutation.dart';
import 'table_blueprint.dart';

const pageSize = 16;
const draftLimit = 64;
Json newColumn() => {'id': uid(), 'name': '', 'type': 'TEXT'};
Json newTable() => {
  'id': uid(),
  'kind': 'create',
  'table': '',
  'fields': [newColumn()],
};
List<Json> entriesOf(dynamic source) =>
    List<Json>.from(source as List? ?? const []);
Json duplicate(Json source) => jsonDecode(jsonEncode(source)) as Json;
List<Json> operations(Json draft) => entriesOf(draft['ops']);
List<Json> columnsOf(Json op) => entriesOf(op['fields']);
bool blankTable(Json op) {
  if (op['kind'] != 'create' || op['table'] != '') return false;
  final fields = columnsOf(op);
  if (fields.length == 1 &&
      fields.single['name'] == 'ID' &&
      fields.single['type'] == 'INTEGER' &&
      fields.single['primary'] == true &&
      [
        'ref',
        'unique',
        'required',
      ].every((k) => fields.single[k] == null || fields.single[k] == false)) {
    return true;
  }
  return fields.length == 1 &&
      fields.single['name'] == '' &&
      fields.single['type'] == 'TEXT' &&
      ![
        'primary',
        'required',
        'unique',
        'ref',
      ].any((k) => fields.single[k] != null && fields.single[k] != false);
}

// SQLite's ordered substring rules. This is deliberately separate from
// the restricted set of declarations the schema writer can generate.
String sqliteAffinity(String declaration) {
  final type = declaration.trim().toUpperCase();
  if (type.contains('INT')) return 'INTEGER';
  if (type.contains('CHAR') || type.contains('CLOB') || type.contains('TEXT')) {
    return 'TEXT';
  }
  if (type.isEmpty || type.contains('BLOB')) return 'BLOB';
  if (type.contains('REAL') || type.contains('FLOA') || type.contains('DOUB')) {
    return 'REAL';
  }
  return 'NUMERIC';
}

String scalarStorage(Object? value) => switch (value) {
  int() => 'INTEGER',
  double() => 'REAL',
  _ => 'TEXT',
};

String valueEditor(String declaration, {Object? original, String? storage}) {
  final affinity = sqliteAffinity(declaration);
  if (affinity != 'BLOB') return affinity;
  // Absence of a declaration gives the column no coercion. Retain the
  // storage class of this particular value, including numeric-looking text.
  final choice = storage ?? scalarStorage(original);
  if (!const {'INTEGER', 'REAL', 'TEXT'}.contains(choice)) {
    throw const DesignIssue('Choose a supported value format.');
  }
  return choice;
}

String friendlyType(String declaration) {
  if (declaration.trim().isEmpty) return 'Unspecified';
  final affinity = sqliteAffinity(declaration);
  if (affinity == 'BLOB') return declaration;
  return typeGuide[affinity]!.first;
}

bool sameAffinity(String a, String b) => sqliteAffinity(a) == sqliteAffinity(b);

ColumnAffinity affinity(String name) => ColumnAffinity.values.firstWhere(
  (v) => typeGuide.containsKey(name) && v.sql == name,
  orElse: () => throw DesignIssue('The $name type can only be read in Design.'),
);
EditTarget editTarget(Relation t) => EditTarget(
  table: t.name,
  writable: t.fields.where((f) => !f.generated).map((f) => f.name),
  eligibleKeys: t.keys.map(VerifiedKey.new),
);

TableBlueprint blueprint(Json op, {Relation? stored}) => TableBlueprint(
  title: op['table'],
  fields: columnsOf(op).map((field) {
    final Json? ref = field['ref'];
    final source = stored?.fields
        .where((c) => c.name == field['source'] && c.name == field['id'])
        .firstOrNull;
    final original = source != null && source.type == field['type']
        ? source.type
        : null;
    return DesignColumn(
      id: field['id'],
      name: field['name'],
      storedDeclaration: original,
      type: original == null
          ? affinity(field['type'])
          : ColumnAffinity.values.firstWhere(
              (a) => a.sql == sqliteAffinity(original),
            ),
      primaryKey: field['primary'] == true,
      notNull: field['required'] == true,
      unique: field['unique'] == true,
      parent: ref == null
          ? null
          : ParentKey(
              tableId: ref['table'],
              columnId: ref['field'],
              tableName: ref['table'],
              columnName: ref['field'],
            ),
    );
  }),
);

/// Input strings stay verbatim in the draft. Only edited numeric cells are
/// converted. Refuse integer overflow and decimal digits lost in a round trip.
Object? typedInput(
  String declaration,
  String? input, {
  Object? original,
  String? storage,
}) {
  final type = valueEditor(declaration, original: original, storage: storage);
  if (input == null) return null;
  if (input.contains('\u0000') || utf8.encode(input).length > 32768) {
    throw const DesignIssue('Use up to 32 KB of text without NUL characters.');
  }
  if (type == 'TEXT') return input;
  final text = input.trim();
  final integer = RegExp(r'^[+-]?\d+$').hasMatch(text);
  if (integer && type != 'REAL') {
    final n = int.tryParse(text, radix: 10);
    if (n == null) throw const DesignIssue('Use a signed 64-bit integer.');
    return n;
  }
  if (type == 'INTEGER') {
    throw const DesignIssue('Enter a whole number or choose SQL NULL.');
  }
  if (!RegExp(r'^[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?$').hasMatch(text)) {
    if (type == 'NUMERIC' && double.tryParse(text) == null) return input;
    throw const DesignIssue('Enter a finite number or choose SQL NULL.');
  }
  final value = double.tryParse(text);
  if (value == null ||
      !value.isFinite ||
      _decimal(text) != _decimal(value.toString())) {
    throw const DesignIssue(
      'This number would lose precision. Use fewer digits or a TEXT column.',
    );
  }
  if (type == 'NUMERIC' && value.truncateToDouble() == value) {
    if (value.abs() >= 9007199254740992) {
      throw const DesignIssue('Enter the complete integer without decimals.');
    }
    return value.toInt();
  }
  if (value.abs() >= 9007199254740992 &&
      BigInt.from(value).toString() != text) {
    throw const DesignIssue('Use an exact integer or a smaller number.');
  }
  return value;
}

String _decimal(String raw) {
  final parts = raw.toLowerCase().replaceFirst(RegExp(r'^[+-]'), '').split('e');
  final digits = parts.first.split('.');
  final all = digits.join().replaceFirst(RegExp(r'^0+'), '');
  if (all.isEmpty) return '0';
  final scale = parts.length == 1 ? 0 : int.tryParse(parts.last);
  if (scale == null) throw const DesignIssue('The exponent is too large.');
  final power =
      scale + all.length - (digits.length == 2 ? digits.last.length : 0);
  return '${all.replaceFirst(RegExp(r'0+$'), '')}e$power';
}

bool matchesKey(
  Iterable<Relation> tables,
  ParentKey parent,
  ColumnAffinity type,
) => tables.any(
  (t) =>
      t.name == parent.tableName &&
      t.fields.any(
        (f) =>
            f.name == parent.columnName &&
            f.unique &&
            sameAffinity(f.type, type.sql),
      ),
);

/// Stable names are resolved only after their prerequisite has committed.
void resolveCreated(Json complete, List<Json> rest) {
  for (final change in rest) {
    for (final field in [change, ...columnsOf(change)]) {
      final Json? ref = field['ref'];
      if (ref == null || ref['table'] != complete['id']) continue;
      final target = columnsOf(complete).firstWhere(
        (f) => f['id'] == ref['field'],
        orElse: () =>
            throw const DesignIssue('The referenced column was removed.'),
      );
      ref['table'] = complete['table'];
      ref['field'] = target['name'];
    }
  }
}

const rowKinds = {'update', 'delete', 'insert'};
String ownerOf(Json op) => op['kind'] == 'create' ? op['id'] : op['table'];
bool isRowOp(Json op) => rowKinds.contains(op['kind']);
List<Json> fieldModels(Relation table) => [
  for (final f in table.fields)
    <String, dynamic>{
      'id': f.name,
      'source': f.name,
      'name': f.name,
      'type': f.type,
      'primary': f.key,
      'required': f.required,
      'unique': f.explicitUnique,
      if (f.parent != null)
        'ref': <String, dynamic>{'table': f.parent, 'field': f.reference},
      if (f.compositeLink) 'composite': true,
      if (f.generated) 'generated': true,
    },
];

/// Project Fix-2 deltas as well as the current structure editor's draft.
List<Json> projectedFields(Relation table, List<Json> changes) {
  var fields = fieldModels(table);
  for (final op in changes.where((o) => o['table'] == table.name)) {
    if (op['kind'] == 'reshape') fields = columnsOf(duplicate(op));
    if (op['kind'] == 'add') fields.addAll(columnsOf(duplicate(op)));
    final field = fields
        .where((f) => f['source'] != null && f['source'] == op['field'])
        .firstOrNull;
    if (field != null) {
      if (op['kind'] == 'rename') field['name'] = op['name'];
      if (op['kind'] == 'link') field['ref'] = op['ref'];
    }
  }
  return fields;
}

String? structureBarrier(Relation t, Iterable<Relation> tables) {
  if (t.rebuildIssue != null) return t.rebuildIssue;
  if (t.keys.any((k) => k.length > 1)) {
    return 'A composite key must stay intact. Keep all its columns.';
  }
  for (final other in tables) {
    for (final f in other.fields) {
      if (f.parent != null &&
          sqliteDesignKey(f.parent!) == sqliteDesignKey(t.name)) {
        return '${other.name}.${f.name} references this table. Its parent key must be preserved.';
      }
    }
  }
  return null;
}

String? nameIssue(String name) {
  if (name.trim().isEmpty) return 'Enter a name.';
  try {
    identifier(name.trim());
  } on Problem catch (e) {
    return e.message;
  }
  return null;
}

String? duplicateName(List<Json> fields) {
  final seen = <String, String>{};
  for (final f in fields) {
    final name = (f['name'] as String).trim();
    if (name.isEmpty) continue;
    final old = seen[sqliteDesignKey(name)];
    if (old != null) {
      return '$old and $name refer to the same column.';
    }
    seen[sqliteDesignKey(name)] = name;
  }
  return null;
}

String fieldRules(Json f) => [
  if (f['required'] == true) 'Required',
  if (f['primary'] == true) 'Primary Key',
  if (f['unique'] == true) 'Unique',
  if (f['ref'] != null) 'Linked',
].join(' · ');

/// Conversion is deliberately stricter than SQLite affinity. Reject any
/// numeric interpretation that would discard spelling or significant bits.
Object? convertValue(Object? value, String before, String after) {
  if (value == null || before == after) return value;
  Never loss() => throw DesignIssue(
    '${literal(value)} cannot become $after without losing information. Keep $before or edit that value first.',
  );
  if (value is! String && value is! num) loss();
  if (value is double && !value.isFinite) loss();
  if (after == 'TEXT') return value.toString();
  if (value is String) {
    Object? parsed;
    try {
      parsed = typedInput(after, value);
    } on DesignIssue {
      loss();
    }
    if (parsed is! num || parsed.toString() != value) loss();
    return parsed;
  }
  final number = value as num;
  if (after == 'REAL') {
    final result = number.toDouble();
    if (number is int && BigInt.from(result) != BigInt.from(number)) loss();
    return result;
  }
  if (number is int) return number;
  if (after == 'NUMERIC' && number.truncateToDouble() != number) return number;
  if (number.truncateToDouble() != number ||
      number.toInt().toDouble() != number ||
      BigInt.from(number) != BigInt.from(number.toInt())) {
    loss();
  }
  return number.toInt();
}

const typeGuide = <String, List<String>>{
  'TEXT': [
    'Text',
    'Aa',
    'Mira, 001',
    'Keeps text, spaces and leading zeroes as written.',
  ],
  'INTEGER': [
    'Whole number',
    '#',
    '12, −5',
    'For counts and whole numbers. Use Text for codes like 001.',
  ],
  'REAL': [
    'Decimal number',
    '.5',
    '8.4, 23.75',
    'For measurements and ratings. Decimal values can be approximate.',
  ],
  'NUMERIC': [
    'Number',
    '±',
    '8, 12.5',
    'SQLite stores numeric values as integers or decimals. Other text can stay text.',
  ],
};

/// Rewrite only typed reference slots. Both planning and history restoration
/// use the same ordered transform. A row patch is opaque user data.
void mapReferences(Json op, List<Json> pending) {
  final String name = op['table'];
  for (final change in pending) {
    for (final field in [change, ...columnsOf(change)]) {
      final Json? ref = field['ref'];
      if (ref == null ||
          sqliteDesignKey(ref['table']) != sqliteDesignKey(name)) {
        continue;
      }
      if (op['kind'] == 'drop' ||
          op['kind'] == 'reshape' &&
              !columnsOf(op).any(
                (f) =>
                    f['source'] != null &&
                    sqliteDesignKey(f['source']) ==
                        sqliteDesignKey(ref['field']),
              )) {
        throw const Problem(
          'Another draft or its history links to this key. Finish or remove that link first.',
        );
      }
    }
  }
  if (op['kind'] == 'create') resolveCreated(op, pending);
  if (op['kind'] == 'rename' || op['kind'] == 'reshape') {
    final renames = <String, String>{};
    if (op['kind'] == 'reshape') {
      for (final f in columnsOf(op)) {
        if (f['source'] != null) renames[f['source']] = f['name'];
      }
    } else if (op['field'] != null) {
      renames[op['field']] = op['name'];
    }
    final tableRename = op['kind'] == 'rename' && op['field'] == null;
    for (final change in pending) {
      if (tableRename &&
          change['table'] == name &&
          change['kind'] != 'create') {
        change['table'] = op['name'];
      }
      for (final field in [change, ...columnsOf(change)]) {
        final Json? ref = field['ref'];
        if (ref == null ||
            sqliteDesignKey(ref['table']) != sqliteDesignKey(name)) {
          continue;
        }
        if (tableRename) ref['table'] = op['name'];
        ref['field'] =
            renames.entries
                .where(
                  (e) =>
                      sqliteDesignKey(e.key) == sqliteDesignKey(ref['field']),
                )
                .firstOrNull
                ?.value ??
            ref['field'];
      }
    }
  }
}

enum ValueKind {
  untouched,
  omitted,
  generatedId,
  unchanged,
  sqlNull,
  empty,
  text,
  number,
  unfinished,
}

class CellValue {
  final ValueKind kind;
  final Object? value;
  final String? raw, issue;
  const CellValue(this.kind, {this.value, this.raw, this.issue});
  factory CellValue.edit(
    Field field, {
    required bool insert,
    required bool changed,
    required String? raw,
    bool omit = false,
    Object? original,
    String? storage,
  }) {
    if (!changed) {
      return CellValue(
        insert ? ValueKind.untouched : ValueKind.unchanged,
        value: original,
      );
    }
    if (omit) {
      if (!insert ||
          !field.autoKey &&
              (field.key || field.required && !field.hasDefault)) {
        return const CellValue(
          ValueKind.unfinished,
          issue: 'This field needs a value.',
        );
      }
      return CellValue(
        field.autoKey ? ValueKind.generatedId : ValueKind.omitted,
      );
    }
    if (raw == null) {
      return field.required || field.autoKey || insert && field.key
          ? CellValue(
              ValueKind.unfinished,
              issue: '${field.name} needs a value.',
            )
          : const CellValue(ValueKind.sqlNull);
    }
    try {
      final typed = typedInput(
        field.type,
        raw,
        original: original,
        storage: storage,
      );
      return CellValue(
        typed is num
            ? ValueKind.number
            : raw.isEmpty
            ? ValueKind.empty
            : ValueKind.text,
        raw: raw,
        value: typed,
      );
    } on DesignIssue catch (e) {
      return CellValue(ValueKind.unfinished, raw: raw, issue: e.message);
    }
  }
}

bool supportsDefaults(Relation table) => table.fields.every(
  (f) => f.generated || f.autoKey || !f.key && (!f.required || f.hasDefault),
);

/// Explicit allowlist, shared by detached and orphan recovery. No recursive
/// traversal of private state, undo deltas, row keys or original snapshots.
Iterable<(String, String)> recoverableFields(Json edit) sync* {
  final input = edit['picked'] ?? edit['text'];
  if (edit['valueMode'] == 'null') {
    yield ('SQL NULL', 'NULL');
  } else if (edit['valueMode'] != 'omit' && input is String) {
    yield ('Value', input);
  }
  if (edit['value'] is Map && edit['value']['name'] is String) {
    yield ('Name', edit['value']['name'] as String);
  }
  if (edit['kind'] == 'create' && edit['table'] is String) {
    yield ('Table name', edit['table'] as String);
  }
  if (edit['kind'] == 'rename' && edit['name'] is String) {
    yield ('New name', edit['name'] as String);
  }
  for (final field in columnsOf(edit)) {
    if (field['name'] is String) yield ('Column name', field['name'] as String);
  }
  for (final e in Json.from(edit['patch'] ?? {}).entries) {
    if (e.value is String || e.value is num || e.value == null) {
      yield (
        e.value == null ? 'SQL NULL' : 'Edited value',
        e.value?.toString() ?? 'NULL',
      );
    }
  }
}
