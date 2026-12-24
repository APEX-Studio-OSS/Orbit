import 'package:orbit/domain/models.dart';

/// A value that was only displayed must never be written back as display text.
class RowEdit {
  final Relation table;
  final Cells? original;
  final List<String> values;
  final List<bool> nulls;
  RowEdit(this.table, this.original)
    : values = [
        for (final (i, _) in table.fields.indexed)
          original?[i]?.toString() ?? '',
      ],
      nulls = [
        for (final (i, f) in table.fields.indexed)
          original == null
              ? f.autoKey || (!f.key && !f.required)
              : original[i] == null,
      ];

  List<int> get visible => [
    for (final (i, f) in table.fields.indexed)
      if (original == null || !f.key) i,
  ];

  Object? _value(int i) {
    final f = table.fields[i];
    if (nulls[i]) {
      if (!f.autoKey && (f.required || f.key)) {
        throw Problem('Enter a value for ${f.name}.');
      }
      return null;
    }
    final input = values[i];
    if (f.key && input.trim().isEmpty) {
      throw Problem('Enter a primary key for ${f.name}.');
    }
    if (f.type == 'INTEGER') {
      final n = int.tryParse(input.trim(), radix: 10);
      if (n == null) throw Problem('Enter a whole number for ${f.name}.');
      return n;
    }
    if (f.type == 'REAL' || f.type == 'NUMERIC') {
      final n = num.tryParse(input.trim());
      if (n == null || !n.isFinite) {
        throw Problem('Enter a finite number for ${f.name}.');
      }
      return f.type == 'REAL' ? n.toDouble() : n;
    }
    return input;
  }

  Statement? build() {
    final row = original;
    final id = identifier(table.name);
    final names = <String>[];
    final args = <Object?>[];
    for (final i in visible) {
      if (row != null &&
          (nulls[i]
              ? row[i] == null
              : row[i] != null && values[i] == row[i].toString())) {
        continue;
      }
      names.add(identifier(table.fields[i].name));
      args.add(_value(i));
    }
    if (names.isEmpty) return null;
    if (row == null) {
      return Statement(
        "INSERT INTO $id (${names.join(', ')}) VALUES (${List.filled(args.length, '?').join(', ')});",
        bindings: [args],
      );
    }
    final key = table.primary;
    if (key == null || row[table.fields.indexOf(key)] is! int) {
      throw const Problem('Editing requires an unambiguous integer key.');
    }
    args.add(row[table.fields.indexOf(key)]);
    final assignments = names.map((name) => '$name = ?').join(', ');
    return Statement(
      'UPDATE $id SET $assignments WHERE ${identifier(key.name)} = ?;',
      bindings: [args],
    );
  }
}
