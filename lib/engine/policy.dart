import 'dart:convert';
import 'package:sqlite3/sqlite3.dart';
import '../domain/models.dart';
import 'native.dart';

// Token boundaries matter for comments, quoted names, strings and top-level
// WHERE. SQLite remains the parser and decides every object access.
final _token = RegExp(
  r'''--[^\n]*|/\*[\s\S]*?\*/|'(?:''|[^'])*'|"(?:""|[^"])*"|\[[^\]]*\]|[\p{L}\p{M}\p{N}_]+|[^\s]''',
  unicode: true,
);
List<RegExpMatch> tokens(String sql) => _token.allMatches(sql).toList();
bool hasSqlComment(String sql) => _token
    .allMatches(sql)
    .any((m) => m[0]!.startsWith('--') || m[0]!.startsWith('/*'));

const _verbs = {
  'select',
  'create',
  'alter',
  'insert',
  'update',
  'delete',
  'drop',
};
const _pure = {
  'avg',
  'count',
  'sum',
  'min',
  'max',
  'coalesce',
  'ifnull',
  'nullif',
  'lower',
  'upper',
  'substr',
  'substring',
  'length',
  'abs',
  'round',
  'trim',
  'like',
  'glob',
  'typeof',
  'total',
  'replace',
  'unicode',
  'instr',
  'iif',
};
const _deny = Problem('Unsupported command. Use one allowed SQLite statement.');

class Policy {
  final String sql, verb, table;
  final int where;
  const Policy._(this.sql, this.verb, this.table, this.where);
  bool get read => verb == 'select';
  bool get ddl => {'create', 'drop', 'alter'}.contains(verb);

  factory Policy(String sql, {bool generated = false}) {
    if (utf8.encode(sql).length > 32768) {
      throw const Problem('Keep one statement within 32 KiB.');
    }
    if (sql.contains('\x00')) throw _deny;
    final matches = _token
        .allMatches(sql)
        .where((m) => !m[0]!.startsWith('--') && !m[0]!.startsWith('/*'))
        .toList();
    if (matches.isNotEmpty && matches.last[0] == ';') matches.removeLast();
    final t = matches.map((m) => m[0]!.toLowerCase()).toList();
    if (t.isEmpty || !_verbs.contains(t.first) || t.contains(';')) throw _deny;
    final verb = t.first;
    var depth = 0, where = -1;
    for (final (i, v) in t.indexed) {
      if (v == '(') depth++;
      if (v == ')') depth--;
      if (v == 'where' && depth == 0) where = matches[i].start;
      if (depth < 0 ||
          depth > 32 ||
          v.startsWith('pragma_') ||
          v.startsWith('_orbit') ||
          v.startsWith('sqlite_') ||
          v == String.fromCharCode(96)) {
        throw _deny;
      }
      if (v.startsWith('"') || v.startsWith('[')) {
        if (v.length < 3) throw _deny;
        identifier(v.substring(1, v.length - 1));
      }
    }
    if (depth != 0) {
      throw const Problem('Check the parentheses in your statement.');
    }
    if (verb == 'select') return Policy._(sql, verb, '', where);
    if (t.length < 3 ||
        t.any(
          {
            'select',
            if (!generated) 'returning',
            'conflict',
            'replace',
            'cascade',
            if (!(verb == 'insert' &&
                t.length == (generated ? 7 : 5) &&
                t[3] == 'default' &&
                t[4] == 'values'))
              'default',
            'generated',
            'current_timestamp',
            'current_time',
            'current_date',
            'autoincrement',
            'without',
            'strict',
            'attach',
            'temp',
            'temporary',
            'virtual',
            'trigger',
            'limit',
            'random',
            'randomblob',
            'changes',
            'collate',
            'action',
            'deferrable',
          }.contains,
        )) {
      throw _deny;
    }
    if ((verb == 'update' || verb == 'delete') && where < 0) {
      throw const Problem('Add a WHERE filter to choose which rows to change.');
    }
    if (!generated && t.contains('returning')) throw _deny;
    if (verb == 'update' && (t.contains('from') || t[2] != 'set') ||
        verb == 'insert' && (t[1] != 'into' || !t.contains('values')) ||
        verb == 'delete' && t[1] != 'from') {
      throw _deny;
    }
    if (['create', 'alter', 'drop'].contains(verb) && t[1] != 'table') {
      throw _deny;
    }
    if (verb == 'create' &&
            (t.length < 5 ||
                t[3] != '(' ||
                t.contains('as') ||
                t.contains('on')) ||
        verb == 'alter' &&
            (t.length < 5 ||
                !['add', 'rename'].contains(t[3]) ||
                t.contains('on')) ||
        verb == 'drop' && t.length != 3) {
      throw _deny;
    }
    final raw = matches[verb == 'update' ? 1 : 2][0]!;
    final table = raw.startsWith('"') || raw.startsWith('[')
        ? raw.substring(1, raw.length - 1)
        : raw;
    identifier(table);
    return Policy._(sql, verb, table, where);
  }

  bool allow(int code, String a, String b, String schema) {
    if (a.startsWith('_orbit') ||
        a.startsWith('pragma_') ||
        code == 26 && b.startsWith('_orbit')) {
      return false;
    }
    if (code == 31) {
      return _pure.contains(b) ||
          verb == 'alter' &&
              {
                'sqlite_rename_column',
                'sqlite_rename_table',
                'sqlite_rename_test',
                'sqlite_rename_quotefix',
                'printf',
              }.contains(b);
    }
    if (code == 21) return true;
    // UNIQUE and non-rowid PRIMARY KEY create SQLite-owned indexes.
    if (code == 1) {
      return verb == 'create' &&
          schema == 'main' &&
          a.startsWith('sqlite_autoindex_') &&
          b == table.toLowerCase();
    }
    if (a.startsWith('sqlite_')) {
      return ddl && {9, 18, 20, 23}.contains(code);
    }
    if (code == 20) return schema == 'main' || schema.isEmpty;
    if (read) return false;
    if (code == 26) {
      return verb == 'alter' && a == 'main' && b == table.toLowerCase();
    }

    if (a != table.toLowerCase() || schema != 'main') return false;
    return switch (verb) {
      'insert' => code == 18,
      'update' => code == 23,
      'delete' => code == 9,
      'create' => code == 2,
      'drop' => code == 11 || code == 9,
      _ => false,
    };
  }

  T run<T>(Database db, int stop, T Function(PreparedStatement stmt) use) =>
      guarded(db, allow, stop, () {
        final stmt = db.prepare(sql, vtab: false, checkNoTail: true);
        try {
          if (stmt.isReadOnly != read) throw _deny;
          return use(stmt);
        } finally {
          stmt.close();
        }
      });
}

Object? cell(Object? value) {
  if (value == null ||
      value is int ||
      value is double && value.isFinite ||
      value is String && !value.contains('\x00')) {
    return value;
  }
  throw const Problem(
    'Use finite numbers or text. Binary and NUL values are unsupported.',
  );
}

Grid preview(
  PreparedStatement stmt, [
  Cells params = const [],
  int limit = 100,
]) {
  final cursor = stmt.selectCursor(params);
  final rows = <Cells>[];
  var bytes = 0;
  while (cursor.moveNext()) {
    final row = cursor.current.values.map(cell).toList();
    bytes += utf8.encode(jsonEncode(row)).length;
    if (rows.length == limit || bytes > 65536) {
      return Grid(cursor.columnNames, rows, true);
    }
    rows.add(row);
  }
  return Grid(cursor.columnNames, rows);
}
