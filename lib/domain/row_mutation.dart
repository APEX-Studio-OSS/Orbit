import 'table_blueprint.dart';

/// A prepared statement plus its typed bindings. Map to Orbit's existing
/// statement representation. The existing renderer owns SQL literal quoting.
class DesignMutation {
  DesignMutation(this.sql, Iterable<Object?> args)
    : arguments = List.unmodifiable(args);
  final String sql;
  final List<Object?> arguments;
}

/// Build this exclusively from live worker metadata. Neither clipboard nor
/// saved UI state can certify a unique key. Only supply keys whose complete
/// columns are real, non-partial, non-expression, collation-compatible keys.
class VerifiedKey {
  VerifiedKey(Iterable<String> columnNames)
    : columns = List.unmodifiable(columnNames);
  final List<String> columns;
}

class EditTarget {
  EditTarget({
    required this.table,
    required Iterable<String> writable,
    required Iterable<VerifiedKey> eligibleKeys,
  }) : writable = Set.unmodifiable(writable),
       eligibleKeys = List.unmodifiable(eligibleKeys);

  final String table;
  final Set<String> writable;
  final List<VerifiedKey> eligibleKeys;

  static void _checkValue(Object? value) {
    if (value == null || value is int) return;
    if (value is double && value.isFinite) return;
    if (value is String && !value.contains('\u0000')) return;
    throw const DesignIssue('This value cannot be edited safely in the grid.');
  }

  /// Prefer the declared primary key, then a real unique key. A NULL in
  /// even one key part makes that candidate unsuitable for direct editing.
  VerifiedKey? keyFor(Map<String, Object?> original) {
    for (final key in eligibleKeys) {
      if (key.columns.isEmpty ||
          key.columns.toSet().length != key.columns.length) {
        continue;
      }
      if (key.columns.every((name) {
        final v = original[name];
        return v is int ||
            (v is double && v.isFinite) ||
            (v is String && !v.contains('\u0000'));
      })) {
        return key;
      }
    }
    return null;
  }

  void _checkPatch(Map<String, Object?> patch) {
    for (final item in patch.entries) {
      if (!writable.contains(item.key)) {
        throw const DesignIssue(
          'This column is no longer editable. Refresh the table.',
        );
      }
      _checkValue(item.value);
    }
  }

  /// Omitted keys use the database default. A map entry with a null value
  /// explicitly requests SQL NULL. The absence of an edit is never an INSERT.
  DesignMutation insert(
    Map<String, Object?> supplied, {
    required IdentifierWriter identifier,
  }) {
    if (supplied.isEmpty) throw const DesignIssue('Enter a value first.');
    _checkPatch(supplied);
    final columns = supplied.keys.map(identifier).join(', ');
    final slots = List.filled(supplied.length, '?').join(', ');
    return DesignMutation(
      'INSERT INTO ${identifier(table)} ($columns) VALUES ($slots);',
      supplied.values,
    );
  }

  /// A null plan denotes a no-op. Old key values remain in WHERE even if
  /// the user edits that key. Only explicitly edited values are candidates.
  DesignMutation? update(
    Map<String, Object?> original,
    Map<String, Object?> patch, {
    required IdentifierWriter identifier,
  }) {
    _checkPatch(patch);
    final delta = <String, Object?>{};
    for (final item in patch.entries) {
      if (!original.containsKey(item.key)) {
        throw const DesignIssue(
          'This row is incomplete. Reload before editing.',
        );
      }
      final before = original[item.key];
      _checkValue(before);
      final after = item.value;
      if (before != after || before.runtimeType != after.runtimeType) {
        delta[item.key] = after;
      }
    }
    if (delta.isEmpty) return null;
    final key = keyFor(original);
    if (key == null) {
      throw const DesignIssue(
        'Orbit cannot identify one row safely. Use a primary or unique key.',
      );
    }
    final sets = delta.keys.map((k) => '${identifier(k)} = ?').join(', ');
    final where = key.columns.map((k) => '${identifier(k)} = ?').join(' AND ');
    return DesignMutation(
      'UPDATE ${identifier(table)} SET $sets WHERE $where;',
      [...delta.values, for (final name in key.columns) original[name]],
    );
  }
}
