import 'models.dart';
import '../engine/policy.dart';

class ErrorHelp {
  final String guidance;
  final String? suggestion;
  const ErrorHelp(this.guidance, [this.suggestion]);
}

// Compare one insertion, deletion, replacement or transposition. Only use
// a unique match in a currently visible table on the same database.
bool _near(String a, String b) {
  if (a.length > b.length) return _near(b, a);
  if (a.length < 3 || b.length - a.length > 1 || a == b) return false;
  var i = 0;
  while (i < a.length && a[i] == b[i]) {
    i++;
  }
  if (b.length > a.length) return a.substring(i) == b.substring(i + 1);
  return a.substring(i + 1) == b.substring(i + 1) ||
      i + 1 < a.length &&
          a[i] == b[i + 1] &&
          a[i + 1] == b[i] &&
          a.substring(i + 2) == b.substring(i + 2);
}

ErrorHelp explain(Attempt entry, List<Relation> visible) {
  final error = (entry.error ?? '').toLowerCase();
  if (error.contains('duplicate column name')) {
    final name = entry.error!.split(':').last.trim();
    return ErrorHelp(
      '“$name” is already a column. ID and id name the same column. Keep one or rename the other.',
    );
  }
  if (error.contains('no such table') || error.contains('no such column')) {
    final table = error.contains('no such table');
    final unknown = error.split(':').last.trim();
    final pieces = tokens(entry.sql);
    final words = pieces.map((m) => m[0]!.toLowerCase()).toList();
    final from = words.indexOf('from');
    final candidates = table
        ? visible.map((t) => t.name)
        : visible
              .where(
                (t) =>
                    from >= 0 &&
                    from + 1 < words.length &&
                    words[from + 1].replaceAll('"', '') == t.name.toLowerCase(),
              )
              .expand((t) => t.fields.map((f) => f.name));
    final near = candidates
        .where((n) => _near(unknown, n.toLowerCase()))
        .toSet();
    final occurrences = pieces.where((m) => m[0]!.toLowerCase() == unknown);
    final reason =
        table &&
            entry.databaseName != null &&
            RegExp(r'^[\w ]{1,80}$').hasMatch(unknown)
        ? '${entry.error!.split(":").last.trim()} doesn’t exist in ${entry.databaseName}. Check the table or database name.'
        : 'SQLite could not find that ${table ? "table" : "column"}. Check the spelling and the database used for this entry.';
    if (near.length == 1 &&
        occurrences.length == 1 &&
        words.firstOrNull == 'select' &&
        !words.contains('join') &&
        !hasSqlComment(entry.sql) &&
        !words.take(words.length - 1).contains(';')) {
      final at = occurrences.single;
      if (!table ||
          from >= 0 && from + 1 < pieces.length && pieces[from + 1] == at) {
        return ErrorHelp(
          '$reason The current schema has a possible match, ${near.single}. Check it before running.',
          entry.sql.replaceRange(at.start, at.end, quote(near.single)),
        );
      }
    }
    return ErrorHelp('$reason Inspect tables in Design.');
  }
  if (error.contains('ambiguous')) {
    return const ErrorHelp(
      'More than one table has this column. Prefix it with the table name or alias.',
    );
  }
  if (error.contains('not null') || entry.errorCode == 1299) {
    return const ErrorHelp(
      'A required column has no value. Inspect the table and provide that value.',
    );
  }
  if (error.contains('unique') ||
      error.contains('primary key') ||
      entry.errorCode == 1555) {
    if (RegExp(r'\.id\s*$').hasMatch(error)) {
      return const ErrorHelp('This ID already exists. Enter a different ID.');
    }
    return const ErrorHelp(
      'This key already exists. Browse the rows and choose a different unique value.',
    );
  }
  if (error.contains('check constraint') || entry.errorCode == 275) {
    return const ErrorHelp(
      'A value breaks a CHECK rule. Inspect the table definition and use a value within the allowed range.',
    );
  }
  if (error.contains('foreign key') || entry.errorCode == 787) {
    return const ErrorHelp(
      'A linked row needs a matching parent. Inspect both tables and check the key values.',
    );
  }
  if (error.contains('syntax') ||
      error.contains('incomplete') ||
      error.contains('parentheses')) {
    return const ErrorHelp(
      'SQLite could not parse the statement. Check the nearby keyword, commas, quotes and parentheses.',
    );
  }
  if (error.contains('where')) {
    return const ErrorHelp(
      'This change needs a WHERE condition. Run a SELECT with the same filter to check the target rows.',
    );
  }
  if (error.contains('unsupported command') ||
      error.contains('single supported')) {
    return const ErrorHelp(
      'Unsupported command. Check the spelling. To switch databases, use USE followed by the database name.',
    );
  }
  if (error.contains('unknown or archived database')) {
    return const ErrorHelp(
      'Database unavailable. Check the name or restore the archived database.',
    );
  }
  if (error.contains('limit') ||
      error.contains('32 kib') ||
      error.contains('smaller') ||
      error.contains('too many')) {
    return const ErrorHelp(
      'This exceeds the supported SQL or resource limits. Simplify the query.',
    );
  }
  return const ErrorHelp(
    'The statement could not finish. Review the exact message, inspect the database in Design and check the recorded result before making changes.',
  );
}
