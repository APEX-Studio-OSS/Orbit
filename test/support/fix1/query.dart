import 'package:orbit/domain/models.dart';

class Query {
  String source = '',
      join = '',
      left = '',
      right = '',
      mode = 'LEFT',
      filter = '',
      operator = '=',
      value = '',
      order = '',
      limit = '';
  bool descending = false;
  final selected = <String>{};
  final List<Relation> tables;
  Query(this.tables) {
    source = tables.firstOrNull?.name ?? '';
    for (final child in tables) {
      for (final col in child.fields) {
        if (col.parent == null) continue;
        final parent = tables
            .where((t) => t.name.toLowerCase() == col.parent!.toLowerCase())
            .firstOrNull;
        if (parent == null || parent.name == child.name) continue;
        source = parent.name;
        join = child.name;
        left =
            parent.fields
                .where(
                  (field) =>
                      field.name.toLowerCase() == col.reference!.toLowerCase(),
                )
                .firstOrNull
                ?.name ??
            col.reference!;
        right = col.name;
        return;
      }
    }
  }
  Query.copy(Query original)
    : tables = original.tables,
      source = original.source,
      join = original.join,
      left = original.left,
      right = original.right,
      mode = original.mode,
      filter = original.filter,
      operator = original.operator,
      value = original.value,
      order = original.order,
      limit = original.limit,
      descending = original.descending {
    selected.addAll(original.selected);
  }

  String _filterValue() {
    final alias = filter.split('.').first;
    final table = tables.firstWhere(
      (t) => t.name == (alias == 's' ? source : join),
    );
    final field = table.getField(filter.split('.').last);
    if (operator == 'LIKE' ||
        !{'INTEGER', 'REAL', 'NUMERIC'}.contains(field.type)) {
      return literal(value);
    }
    // Only numeric fields accept finite decimal literals. Other comparisons
    // preserve exact user input, including padding and leading zeroes.
    final parsed = num.tryParse(value);
    if (parsed != null && !parsed.isFinite) {
      throw const Problem('Use a finite number for this filter.');
    }
    if (parsed == null || value.trim().toLowerCase().contains('0x')) {
      return literal(value);
    }
    return literal(parsed);
  }

  String column(String c) {
    final parts = c.split('.');
    return '${parts.first}.${identifier(parts.last)}';
  }

  String get sql {
    if (source.isEmpty) throw const Problem('Create a table first.');
    if (join.isNotEmpty && (left.isEmpty || right.isEmpty)) {
      throw const Problem('Choose both join keys.');
    }
    final count = int.tryParse(limit);
    if (limit.isNotEmpty && (count == null || count < 1 || count > 10000)) {
      throw const Problem('Limit must be 1 to 10,000.');
    }
    final items = selected.isEmpty ? '*' : selected.map(column).join(', ');
    final comparison = filter.isEmpty || operator.contains('NULL')
        ? operator
        : '$operator ${_filterValue()}';
    final parts = [
      'SELECT $items',
      'FROM ${identifier(source)} AS s',
      if (join.isNotEmpty)
        '$mode JOIN ${identifier(join)} AS r\n  ON s.${identifier(left)} = r.${identifier(right)}',
      if (filter.isNotEmpty) 'WHERE ${column(filter)} $comparison',
      if (order.isNotEmpty)
        'ORDER BY ${column(order)}${descending ? " DESC" : ""}',
      if (count != null) 'LIMIT $count',
    ];
    return '${parts.join("\n")};';
  }
}
