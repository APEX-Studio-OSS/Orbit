import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/engine/policy.dart';
import 'package:orbit/engine/schema.dart';
import 'package:orbit/data/store.dart';

const maxFile = 4 * 1024 * 1024;
const maxBackup = 12 * 1024 * 1024;

// Keep ORB1 readable. ORB2 decodes one bounded JSON record at a time,
// so increasing the transfer ceiling does not triple the decoded object tree.
Uint8List _backup(Database db, List<Relation> tables) {
  final out = BytesBuilder();
  void append(Object value) {
    final record = utf8.encode(jsonEncode(value));
    if (record.length > 1024 * 1024 ||
        out.length + record.length + 41 > maxBackup) {
      throw const Problem(
        'This backup exceeds the encoded limit. Keep the database and export smaller tables separately.',
      );
    }
    out.add(record);
    out.addByte(10);
  }

  append([
    for (final t in tables) [t.name, t.sql, t.count],
  ]);
  for (final t in tables) {
    final scan = db.prepare('SELECT * FROM ${identifier(t.name)}');
    try {
      final rows = scan.selectCursor();
      while (rows.moveNext()) {
        append(rows.current.values.map(cell).toList());
      }
    } finally {
      scan.close();
    }
  }
  final payload = out.takeBytes();
  final bytes = Uint8List(40 + payload.length);
  bytes.setAll(0, ascii.encode('ORB2'));
  ByteData.sublistView(bytes).setUint32(4, 40);
  bytes.setAll(8, sha256.convert(payload).bytes);
  bytes.setAll(40, payload);
  return bytes;
}

void _readRecords(Database db, Uint8List payload) {
  var offset = 0;
  List next() {
    final end = payload.indexOf(10, offset);
    if (end <= offset || end - offset > 1024 * 1024) throw invalid;
    final value = jsonDecode(
      utf8.decode(Uint8List.sublistView(payload, offset, end)),
    );
    offset = end + 1;
    if (value is! List) throw invalid;
    return value;
  }

  final tables = next();
  if (tables.length > 32) throw invalid;
  db.execute('PRAGMA defer_foreign_keys=ON');
  for (final t in tables) {
    if (t is! List ||
        t.length != 3 ||
        t[0] is! String ||
        t[1] is! String ||
        t[2] is! int ||
        t[2] < 0 ||
        t[2] > payload.length) {
      throw invalid;
    }
    final plan = Policy(t[1]);
    if (plan.verb != 'create' || plan.table != t[0]) throw invalid;
    plan.run(db, 0, (stmt) => stmt.execute());
  }
  for (final t in tables) {
    final id = identifier(t[0]);
    final width = db.select('PRAGMA table_info($id)').length;
    if (width < 1 || width > 32) throw invalid;
    final put = db.prepare(
      "INSERT INTO $id VALUES (${List.filled(width, '?').join(',')})",
    );
    try {
      for (var i = 0; i < t[2]; i++) {
        final row = next();
        if (row.length != width) throw invalid;
        put.execute(row.map(cell).toList());
      }
    } finally {
      put.close();
    }
  }
  if (offset != payload.length) throw invalid;
  validate(db);
}

const invalid = Problem(
  'Invalid Orbit file. Check its format, size and checksum.',
);
String csvField(Object? value) {
  if (value == null) return r'\N';
  var s = value.toString();
  if (value is String && RegExp(r'^[\s\x00-\x1f]*[=+\-@]').hasMatch(s)) {
    s = "'$s";
  }
  return quote(s);
}

Uint8List exportData(Database db, String kind, [String? table]) {
  db.execute('BEGIN');
  try {
    final bytes = BytesBuilder();
    void add(String s) {
      bytes.add(utf8.encode(s));
      if (bytes.length > maxFile - 40) {
        throw const Problem('Export exceeds 4 MiB.');
      }
    }

    final tables = schema(db);
    if (kind == 'backup') return _backup(db, tables);
    if (kind == 'sql') add('PRAGMA foreign_keys=OFF;\nBEGIN;\n');
    for (final t in tables) {
      if (kind == 'csv' && table != t.name) continue;
      if (kind == 'sql') add('${t.sql};\n');
      if (kind == 'csv') {
        add('${t.fields.map((f) => csvField(f.name)).join(",")}\r\n');
      }
      final stmt = db.prepare('SELECT * FROM ${identifier(t.name)}');
      try {
        final cursor = stmt.selectCursor();
        while (cursor.moveNext()) {
          final values = cursor.current.values.map(cell);
          if (kind == 'csv') add('${values.map(csvField).join(",")}\r\n');
          if (kind == 'sql') {
            add(
              'INSERT INTO ${quote(t.name)} VALUES (${values.map(literal).join(", ")});\n',
            );
          }
        }
      } finally {
        stmt.close();
      }
    }
    if (kind == 'sql') {
      add('COMMIT;\nPRAGMA foreign_keys=ON;\nPRAGMA foreign_key_check;\n');
    }
    return bytes.takeBytes();
  } finally {
    db.execute('ROLLBACK');
  }
}

// Single versioned payload. No paths, archive decompression or script runner.
String restore(Store store, String name, Uint8List bytes) {
  if (bytes.length < 42 ||
      bytes.length > maxBackup ||
      ByteData.sublistView(bytes).getUint32(4) != 40) {
    throw invalid;
  }
  final version = ascii.decode(bytes.take(4).toList(), allowInvalid: true);
  if (version != 'ORB2' && (version != 'ORB1' || bytes.length > maxFile)) {
    throw invalid;
  }
  final payload = Uint8List.sublistView(bytes, 40);
  if (sha256.convert(payload).toString() !=
      Digest(bytes.sublist(8, 40)).toString()) {
    throw invalid;
  }
  if (version == 'ORB2') {
    return store.create(name, load: (db) => _readRecords(db, payload));
  }
  final tables = jsonDecode(utf8.decode(payload));
  if (tables is! List || tables.length > 32) throw invalid;
  return store.create(
    name,
    load: (db) {
      db.execute('PRAGMA defer_foreign_keys=ON');
      for (final t in tables) {
        if (t is! Json || t.keys.join(',') != 'name,definition,rows') {
          throw invalid;
        }
        final plan = Policy(t['definition']);
        if (plan.verb != 'create' || plan.table != t['name']) throw invalid;
        plan.run(db, 0, (stmt) => stmt.execute());
      }
      for (final t in tables) {
        final id = identifier(t['name']);
        final width = db.select('PRAGMA table_info($id)').length;
        final put = db.prepare(
          "INSERT INTO $id VALUES (${List.filled(width, '?').join(',')})",
        );
        try {
          for (final row in t['rows']) {
            if (row is! List || row.length != width) throw invalid;
            put.execute(row.map(cell).toList());
          }
        } finally {
          put.close();
        }
      }
      validate(db);
    },
  );
}

// RFC-style double quoting. An unquoted \N is SQL NULL.
Grid parseCsv(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > 262144) {
    throw const Problem('Use a UTF-8 CSV file up to 256 KiB.');
  }
  final s = utf8.decode(bytes);
  final data = <Cells>[];
  var row = <Object?>[],
      value = StringBuffer(),
      quoted = false,
      inside = false,
      ended = false;
  Never bad() => throw Problem(
    'Invalid CSV at record ${data.length + 1}. Check quotes and column count.',
  );
  for (var i = 0; i <= s.length; i++) {
    final ch = i == s.length ? '\n' : s[i];
    if (inside) {
      if (ch == '"') {
        if (i + 1 < s.length && s[i + 1] == '"') {
          value.write('"');
          i++;
        } else {
          inside = false;
          ended = true;
        }
      } else {
        value.write(ch);
      }
    } else if (ch == ',' || ch == '\r' || ch == '\n') {
      if (i == s.length && row.isEmpty && !quoted && value.isEmpty) break;
      row.add(!quoted && value.toString() == r'\N' ? null : value.toString());
      if (row.length > 32) bad();
      value = StringBuffer();
      quoted = ended = false;
      if (ch != ',') {
        if (ch == '\r' && i + 1 < s.length && s[i + 1] == '\n') i++;
        if (data.isNotEmpty && row.length != data.first.length ||
            data.length > 500) {
          bad();
        }
        data.add(row);
        row = <Object?>[];
      }
    } else if (ch == '"' && value.isEmpty && !ended) {
      inside = quoted = true;
    } else if (ch == '"' || ended) {
      bad();
    } else {
      value.write(ch);
    }
  }
  if (inside ||
      data.length < 2 ||
      data.first.any((h) => h == null || h == '') ||
      data.first.toSet().length != data.first.length) {
    bad();
  }
  return Grid(data.removeAt(0).cast<String>(), data);
}

Statement importCsv(Relation t, Grid data, List<String> fields) {
  if (fields.toSet().length != fields.length ||
      fields.length != data.columns.length) {
    throw const Problem('Map each header to a different column.');
  }
  final rows = <Cells>[];
  for (final (index, row) in data.rows.indexed) {
    final args = <Object?>[];
    for (final (i, value) in row.indexed) {
      final field = t.getField(fields[i]);
      final typed = switch (field.type) {
        'INTEGER' => int.tryParse('$value'),
        'REAL' => double.tryParse('$value'),
        _ => value,
      };
      if (typed == null && (value != null || field.required)) {
        throw Problem(
          'Invalid ${field.type} in record ${index + 2}, ${field.name}.',
        );
      }
      args.add(cell(typed));
    }
    rows.add(args);
  }
  return Statement(
    "INSERT INTO ${quote(t.name)} (${fields.map(quote).join(', ')}) VALUES (${fields.map((_) => '?').join(', ')});",
    bindings: rows,
  );
}
