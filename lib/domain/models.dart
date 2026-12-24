import 'dart:convert';
import 'package:uuid/uuid.dart';

typedef Json = Map<String, dynamic>;
typedef Cells = List<Object?>;
String uid() => const Uuid().v4();
String amount(int count, String noun) => '$count $noun${count == 1 ? "" : "s"}';
String dateKey(DateTime time) =>
    time.toLocal().toIso8601String().substring(0, 10);
String quote(String s) => '"${s.replaceAll('"', '""')}"';
String literal(Object? v) => v == null
    ? 'NULL'
    : v is num
    ? '$v'
    : "'${v.toString().replaceAll("'", "''")}'";
String display(Object? v) => switch (v) {
  null => 'NULL',
  '' => '""',
  String text
      when const {
            'NULL',
            'Auto',
            'Unset',
            'Required',
            'Default',
            'New',
          }.contains(text) ||
          text.contains('"') ||
          text.contains('\\') ||
          text.trim() != text ||
          text.contains(RegExp(r'[\x00-\x1f]')) =>
    jsonEncode(text),
  _ => '$v',
};
String spokenValue(Object? value) => switch (value) {
  null => 'Database null',
  '' => 'Empty text',
  String s => 'Text ${display(s)}',
  _ => 'Number $value',
};

/// Tab-delimited records. Text (including headers) uses JSON string escaping.
/// SQL NULL and numbers are the only unquoted fields.
String exchangeValue(Object? value) =>
    value is String ? jsonEncode(value) : literal(value);

String projectName(String s) {
  final n = s.trim();
  if (n
          .replaceAll(
            RegExp(r'[\s\p{Cf}\p{Cc}\p{M}\u2800\u3164\uffa0]', unicode: true),
            '',
          )
          .isEmpty ||
      n.length > 60) {
    throw const Problem('Choose a visible name up to 60 characters.');
  }
  return n;
}

String identifier(String s) {
  if (!RegExp(
        r'^[\p{L}_][\p{L}\p{M}\p{N}_ ]{0,47}$',
        unicode: true,
      ).hasMatch(s) ||
      RegExp('^(sqlite_|_orbit|pragma_)', caseSensitive: false).hasMatch(s)) {
    throw const Problem(
      'Start a name with a letter. Use letters, numbers, spaces or underscores.',
    );
  }
  return quote(s);
}

const staleChatScope = Problem(
  'This chat changed. Review the latest details before continuing.',
  -51,
);

class Problem implements Exception {
  final String message;
  final int? code;
  const Problem(this.message, [this.code]);
  @override
  String toString() => message;
}

class Grid {
  final List<String> columns;
  final List<Cells> rows;
  final bool more;
  Grid(List<String> headings, List<Cells> values, [this.more = false])
    : columns = List.unmodifiable(headings),
      rows = List.unmodifiable(
        values.map((r) => List<Object?>.unmodifiable(r)),
      );
  Json toJson() => {'columns': columns, 'rows': rows, 'more': more};
  factory Grid.parse(Json j) => Grid(
    List<String>.from(j['columns']),
    List<Cells>.from(j['rows']),
    j['more'],
  );
  String get count => more
      ? '${rows.length}+ rows'
      : '${rows.length} ${rows.length == 1 ? "row" : "rows"}';
  String get text =>
      [columns, ...rows].map((r) => r.map(exchangeValue).join('\t')).join('\n');
}

class Field {
  final String name, type;
  final bool generated;
  final bool key,
      required,
      unique,
      autoKey,
      explicitUnique,
      compositeLink,
      hasDefault;
  final String? parent, reference, defaultSql;
  const Field(
    this.name,
    this.type,
    this.key,
    this.required,
    this.parent,
    this.reference, {
    this.unique = false,
    this.autoKey = false,
    this.generated = false,
    this.hasDefault = false,
    this.defaultSql,
    this.explicitUnique = false,
    this.compositeLink = false,
  });

  String get parentRange => required || autoKey ? '1' : '0..1';
  String get childRange => unique ? '0..1' : '0..N';
}

class Relation {
  final String name, sql;
  final List<Field> fields;
  final int count;
  final List<List<String>> keys;
  final String? rebuildIssue;
  const Relation(
    this.name,
    this.sql,
    this.fields,
    this.count, {
    this.keys = const [],
    this.rebuildIssue,
  });
  Field? get primary {
    final keys = fields.where((f) => f.key);
    return keys.length == 1 && keys.first.type == 'INTEGER' ? keys.first : null;
  }

  Field getField(String name) => fields.firstWhere((c) => c.name == name);
}

class Statement {
  final String sql;
  final List<Cells> bindings;
  final List<String>? link;
  // Only the worker attaches a frozen, revision-bound visual operation.
  final String? design;
  Statement(
    this.sql, {
    List<Cells> bindings = const [[]],
    List<String>? link,
    this.design,
  }) : link = link == null ? null : List.unmodifiable(link),
       bindings = List.unmodifiable(
         bindings.map((r) => List<Object?>.unmodifiable(r)),
       );
  Json? get visual => design == null ? null : jsonDecode(design!);
  bool get grouped => visual?['format'] == 3;
  String get kind =>
      grouped &&
          (visual?['definition'] == true ||
              (visual?['commands'] as List).length > 1)
      ? 'operation'
      : link != null
      ? 'link'
      : bindings.length > 1
      ? 'batch'
      : 'sql';
  String get source {
    if (bindings.first.isEmpty) return sql;
    if (bindings.length == 1) {
      var index = 0;
      final rendered = sql.replaceAllMapped(
        RegExp(r'''(?:"(?:""|[^"])*"|'(?:''|[^'])*'|\?)'''),
        (match) {
          if (match[0] != '?') return match[0]!;
          if (index >= bindings.single.length) {
            throw const Problem('Missing bound value.');
          }
          return literal(bindings.single[index++]);
        },
      );
      if (index != bindings.single.length) {
        throw const Problem('Extra bound value.');
      }
      return rendered;
    }
    return '$sql\n-- ${bindings.length} parameter sets. First five: ${jsonEncode(bindings.take(5).toList())}';
  }
}

class Review {
  final String id, project, signature, action, table;
  final String? chat;
  final int revision, affected;
  final Grid? before, after;
  final Statement plan;
  const Review(
    this.id,
    this.project,
    this.revision,
    this.plan,
    this.signature,
    this.action,
    this.table,
    this.affected,
    this.before,
    this.after, [
    this.chat,
  ]);
  String completed(String database) => switch (action) {
    'Create' => 'Created $table in $database',
    'Drop' => 'Dropped $table from $database',
    'Alter' || 'Link' || 'Rebuild' => 'Updated $table in $database',
    'Insert into' => 'Inserted ${amount(affected, "row")} in $table',
    'Delete from' => 'Deleted ${amount(affected, "row")} from $table',
    'Update' => 'Updated ${amount(affected, "row")} in $table',
    _ => 'Saved ${amount(plan.visual!["count"], "change")} to $table',
  };
  String get summary =>
      '$action $table · $affected ${affected == 1 ? "row" : "rows"}';
}

class Attempt {
  final String id, sql;
  final Grid? result;
  final String? error, summary, databaseId, databaseName;
  // The receipt belongs to the destination. Preserve the submitting context separately.
  final String? originId, originName;
  final int? errorCode;
  final bool sample, saved;
  final String kind;
  bool get reusable => kind == 'sql';
  const Attempt(
    this.id,
    this.sql, {
    this.result,
    this.error,
    this.summary,
    this.databaseId,
    this.databaseName,
    this.originName,
    this.originId,
    this.errorCode,
    this.sample = false,
    this.saved = false,
    this.kind = 'sql',
  });
  String encode() => jsonEncode({
    'kind': kind,
    if (originId != null) 'originId': originId,
    if (originName != null) 'originName': originName,
    'result': result?.toJson(),
    'error': error,
    'errorCode': errorCode,
    'summary': summary,
  });
  factory Attempt.read(Json row) {
    final Json json = jsonDecode(row['outcome']);
    final String source = row['sql'];
    // Older snapshots stored a migration script or a CSV summary in the SQL field.
    final legacyOperation =
        source.startsWith('CREATE TABLE "_orbit_rebuild"') ||
        source.contains('parameter sets. First five:');
    return Attempt(
      row['id'],
      row['sql'],
      result: json['result'] == null ? null : Grid.parse(json['result']),
      error: json['error'],
      errorCode: json['errorCode'],
      databaseId: row['pid'],
      databaseName: row['db_name'],
      originId: json['originId'],
      originName: json['originName'],
      summary: json['summary'],
      sample: row['sample'] == 1,
      saved: row['saved'] == 1,
      kind: json['kind'] ?? (legacyOperation ? 'operation' : 'sql'),
    );
  }
}

/// Monday across the first row, one week per column in display order.
List<DateTime?> calendarCells(DateTime now, {int weeks = 12}) {
  final today = DateTime(now.year, now.month, now.day);
  final start = today.day - today.weekday + 1 - 7 * (weeks - 1);
  return List.generate(7 * weeks, (i) {
    final day = DateTime(
      today.year,
      today.month,
      start + i ~/ weeks + 7 * (i % weeks),
    );
    return day.isAfter(today) ? null : day;
  });
}
