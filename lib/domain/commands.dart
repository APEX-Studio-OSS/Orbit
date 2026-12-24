import 'dart:convert';
import '../engine/policy.dart';
import 'models.dart';

enum CommandKind { databases, create, use, active, tables, describe }

class CatalogCommand {
  final CommandKind kind;
  final String? name;
  const CatalogCommand(this.kind, [this.name]);

  static CatalogCommand? parse(String sql) {
    if (utf8.encode(sql).length > 32768 || sql.contains('\x00')) {
      throw const Problem('Use one statement up to 32 KiB.');
    }
    final t = tokens(sql).map((m) => m[0]!).toList();
    if (t.isNotEmpty && t.last == ';') t.removeLast();
    final words = t.map((s) => s.toUpperCase()).toList();
    if (words.isEmpty) return null;
    const invalid = Problem(
      'Check the database command. Use one statement and double quotes around names with spaces.',
    );
    String name(int index) {
      if (t.length != index + 1) throw invalid;
      final n = t[index];
      if (n.startsWith('"') && n.length >= 3 && n.endsWith('"')) {
        return projectName(n.substring(1, n.length - 1).replaceAll('""', '"'));
      }
      if (!RegExp(
        r'^[\p{L}_][\p{L}\p{M}\p{N}_]*$',
        unicode: true,
      ).hasMatch(n)) {
        throw invalid;
      }
      return projectName(n);
    }

    switch (words.first) {
      case 'USE':
        return CatalogCommand(CommandKind.use, name(1));
      case 'DESCRIBE':
        return CatalogCommand(CommandKind.describe, name(1));
      case 'SHOW':
        if (words.length == 2 && words.last == 'DATABASES') {
          return const CatalogCommand(CommandKind.databases);
        }
        if (words.length == 2 && words.last == 'TABLES') {
          return const CatalogCommand(CommandKind.tables);
        }
        throw invalid;
      case 'CREATE':
        if (words.length > 1 && words[1] == 'DATABASE') {
          return CatalogCommand(CommandKind.create, name(2));
        }
      case 'SELECT':
        if (words.join(' ') == 'SELECT DATABASE ( )') {
          return const CatalogCommand(CommandKind.active);
        }
    }
    return null;
  }
}

/// Read only an unambiguous object position. Never promote a literal,
/// expression, free-form draft or comment to the conversation list.
String chatTitle(String sql, {String? database}) {
  final fallback =
      database == null || database.isEmpty || database.toLowerCase() == "sql"
      ? 'SQL Query'
      : 'Query In $database';
  if (sql.length > 32768) return fallback;
  final values = tokens(sql)
      .map((m) => m[0]!)
      .where((s) => !s.startsWith('--') && !s.startsWith('/*'))
      .toList();
  if (values.isEmpty ||
      values.any((token) => const {"'", '"', '`', '[', ']'}.contains(token))) {
    return fallback;
  }
  // An unfinished comment or unmatched quote can make text look like
  // an identifier even though the author is still entering a value.
  var depth = 0;
  for (final (index, token) in values.indexed) {
    if (token == '/' && values.elementAtOrNull(index + 1) == '*') {
      return fallback;
    }
    if (token == '(') depth++;
    if (token == ')' && --depth < 0) return fallback;
  }
  if (depth != 0) return fallback;
  if (values.last == ';') values.removeLast();
  final words = values.map((s) => s.toUpperCase()).toList();
  if (words.isEmpty ||
      words.contains(';') ||
      words.contains('JOIN') ||
      words.contains('UNION') ||
      words.contains('INTERSECT') ||
      words.contains('EXCEPT')) {
    return fallback;
  }
  if (words.join(' ') == 'SHOW TABLES') return 'List Tables';
  if (words.join(' ') == 'SHOW DATABASES') return 'List Databases';
  if (words.join(' ') == 'SELECT DATABASE ( )') return 'View Current Database';
  final verb = words.first;
  final from = words.indexOf('FROM');
  final i = switch (verb) {
    'SELECT'
        when from > 1 &&
            words.lastIndexOf('FROM') == from &&
            words.lastIndexOf('SELECT') == 0 =>
      from + 1,
    'INSERT'
        when words.elementAtOrNull(1) == 'INTO' && words.contains('VALUES') =>
      2,
    'DELETE' when from == 1 && words.contains('WHERE') => 2,
    'UPDATE'
        when words.elementAtOrNull(2) == 'SET' && words.contains('WHERE') =>
      1,
    'CREATE' || 'DROP' || 'ALTER' when words.elementAtOrNull(1) == 'TABLE' => 2,
    'DESCRIBE' when words.length == 2 => 1,
    _ => -1,
  };
  if (verb == 'CREATE' &&
      words.elementAtOrNull(1) == 'DATABASE' &&
      words.length == 3) {
    return 'Create A Database';
  }
  if (i < 0 || i >= values.length) return fallback;
  if (verb == 'SELECT' &&
      i + 1 < words.length &&
      !const {
        'WHERE',
        'ORDER',
        'GROUP',
        'HAVING',
        'LIMIT',
      }.contains(words[i + 1])) {
    return fallback;
  }
  if (verb == 'CREATE' &&
          (words.elementAtOrNull(3) != '(' || words.last != ')') ||
      verb == 'ALTER' && words.length < 5 ||
      verb == 'DROP' && words.length != 3 ||
      const {
        'WHERE',
        'SET',
        'VALUES',
        'BY',
        'LIMIT',
        'FROM',
        'AND',
        '=',
      }.contains(words.last)) {
    return fallback;
  }
  var name = values[i];
  if (name.length >= 2 &&
      (name.startsWith('"') && name.endsWith('"') ||
          name.startsWith('[') && name.endsWith(']'))) {
    name = name.substring(1, name.length - 1);
  }
  try {
    identifier(name);
  } on Problem {
    return fallback;
  }
  return switch (verb) {
    'SELECT' => 'View $name',
    'INSERT' => 'Add Rows To $name',
    'UPDATE' => 'Update $name',
    'DELETE' => 'Delete Rows From $name',
    'CREATE' => 'Create $name Table',
    'DROP' => 'Delete $name Table',
    'ALTER' => 'Edit $name Table',
    'DESCRIBE' => 'Describe $name',
    _ => fallback,
  };
}
