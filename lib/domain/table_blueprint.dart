// Pure schema drafting. No database calls, no generated primary key and no
// execution side effects. Supply the application's existing identifier policy.
typedef IdentifierWriter = String Function(String name);
typedef ParentKeyLookup =
    bool Function(ParentKey parent, ColumnAffinity childType);

enum ColumnAffinity {
  integer('INTEGER'),
  real('REAL'),
  text('TEXT'),
  numeric('NUMERIC'),
  blob('BLOB');

  const ColumnAffinity(this.sql);
  final String sql;
}

/// Use stable IDs for identity. Names are snapshots for this revision only.
class ParentKey {
  const ParentKey({
    required this.tableId,
    required this.columnId,
    required this.tableName,
    required this.columnName,
  });

  final String tableId;
  final String columnId;
  final String tableName;
  final String columnName;
}

class DesignColumn {
  const DesignColumn({
    required this.id,
    required this.name,
    required this.type,
    this.primaryKey = false,
    this.notNull = false,
    this.storedDeclaration,
    this.unique = false,
    this.parent,
  });

  final String id;
  final String name;
  final ColumnAffinity type;
  // Only populated from the live table metadata on a guarded rewrite.
  // null means a new type was chosen. Empty means no declaration at all.
  final String? storedDeclaration;

  String get declaration {
    final sql = storedDeclaration;
    if (sql == null) return type.sql;
    if (sql.isEmpty) return '';
    // Simple aliases and precision stay legible. A multiword or unusual
    // name must be exactly one quoted type token, never executable SQL.
    if (RegExp(
      r'^(?:INTEGER|REAL|TEXT|NUMERIC|BLOB|CHAR|VARCHAR|DECIMAL|INT|FLOAT|DOUBLE|NUMBER|NCHAR|NVARCHAR)(?:\(\d+(?:, *\d+)?\))?$',
      caseSensitive: false,
    ).hasMatch(sql)) {
      return sql;
    }
    return '"${sql.replaceAll('"', '""')}"';
  }

  final bool primaryKey;
  final bool notNull;
  final bool unique;
  final ParentKey? parent;
}

class DesignIssue implements Exception {
  const DesignIssue(this.message, {this.columnId});
  final String message;
  final String? columnId;

  @override
  String toString() => message;
}

/// Matches SQLite's ASCII case folding. Strip boundary spaces on new
/// identifiers in the form too. Do not normalize existing database objects.
String sqliteDesignKey(String input) => String.fromCharCodes(
  input.codeUnits.map((u) => u >= 65 && u <= 90 ? u + 32 : u),
);

class TableBlueprint {
  TableBlueprint({required this.title, required Iterable<DesignColumn> fields})
    : fields = List.unmodifiable(fields);

  final String title;
  final List<DesignColumn> fields;

  /// Validate on each committed field edit, again on Save and against
  /// freshly fetched metadata before review. Point at the offending field.
  List<DesignIssue> issues({
    required IdentifierWriter identifier,
    required Iterable<String> occupiedNames,
    required ParentKeyLookup canReference,
    required int maxColumns,
  }) {
    final errors = <DesignIssue>[];
    final name = title.trim();
    if (name.isEmpty) {
      errors.add(const DesignIssue('Name your table.'));
    } else {
      try {
        identifier(name);
      } on Exception {
        errors.add(const DesignIssue('Choose a valid table name.'));
      }
      if (occupiedNames.any(
        (s) => sqliteDesignKey(s) == sqliteDesignKey(name),
      )) {
        errors.add(
          DesignIssue('A table or view named “$name” already exists.'),
        );
      }
    }
    if (fields.isEmpty) errors.add(const DesignIssue('Add a column first.'));
    if (fields.length > maxColumns) {
      errors.add(DesignIssue('Use up to $maxColumns columns.'));
    }
    final names = <String, String>{};
    final identities = <String>{};
    String? primaryName;
    for (final field in fields) {
      final text = field.name.trim();
      void flag(String message) =>
          errors.add(DesignIssue(message, columnId: field.id));
      if (field.id.isEmpty || !identities.add(field.id)) {
        flag('This column lost its identity. Reopen this draft.');
      }
      if (text.isEmpty) {
        flag('Name this column.');
        continue;
      }
      final key = sqliteDesignKey(text);
      final previous = names[key];
      if (previous != null) {
        flag(
          '$previous and $text name the same column. Keep one or rename the other.',
        );
      } else {
        names[key] = text;
      }
      try {
        identifier(text);
      } on Exception {
        flag('Choose a valid column name.');
      }
      if (field.primaryKey) {
        if (primaryName != null) {
          flag('“$primaryName” is already the primary key.');
        }
        primaryName ??= text;
      }
      final parent = field.parent;
      if (parent != null) {
        if (!canReference(parent, field.type)) {
          flag('Select a matching key in this database.');
        } else {
          try {
            identifier(parent.tableName);
            identifier(parent.columnName);
          } on Exception {
            flag('Choose a supported parent key.');
          }
        }
      }
    }
    return List.unmodifiable(errors);
  }

  /// The exact student-facing CREATE statement. Only send this to the
  /// existing guarded statement planner. Never call execute() on this text.
  String createSql({
    required IdentifierWriter identifier,
    required Iterable<String> occupiedNames,
    required ParentKeyLookup canReference,
    required int maxColumns,
  }) {
    final errors = issues(
      identifier: identifier,
      occupiedNames: occupiedNames,
      canReference: canReference,
      maxColumns: maxColumns,
    );
    if (errors.isNotEmpty) throw errors.first;
    final parts = <String>[];
    for (final field in fields) {
      final parent = field.parent;
      final tokens = <String>[
        identifier(field.name.trim()),
        if (field.declaration.isNotEmpty) field.declaration,
        if (field.primaryKey) 'PRIMARY KEY',
        if (field.notNull) 'NOT NULL',
        if (field.unique) 'UNIQUE',
        if (parent != null)
          'REFERENCES ${identifier(parent.tableName)} (${identifier(parent.columnName)})',
      ];
      parts.add('  ${tokens.join(' ')}');
    }
    return 'CREATE TABLE ${identifier(title.trim())} (\n${parts.join(',\n')}\n);';
  }
}
