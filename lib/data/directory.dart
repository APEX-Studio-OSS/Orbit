part of 'store.dart';

/// Android database filenames come only from the UUID registry. Archives
/// retain the same file. No SQLite connection is needed for this estimate.
({int bytes, String revision})? _storage(String main) {
  ({int bytes, String revision}) sample() {
    final files = <String>[];
    final version = StringBuffer();
    var bytes = 0;
    for (final suffix in const ['', '-wal', '-shm', '-journal']) {
      final path = main + suffix;
      try {
        final type = FileSystemEntity.typeSync(path, followLinks: false);
        if (type == FileSystemEntityType.notFound) {
          // stat alone also reports notFound on I/O failure. Only ENOENT
          // on a companion is an ordinary absence.
          File(path).lengthSync();
          throw const FileSystemException('File changed');
        }
        if (type != FileSystemEntityType.file) {
          throw const FileSystemException('Unexpected file type');
        }
        final file = File(path);
        final resolved = file.resolveSymbolicLinksSync();
        if (files.any(
          (other) =>
              other == resolved ||
              FileSystemEntity.identicalSync(other, resolved),
        )) {
          continue;
        }
        final stat = file.statSync();
        if (stat.type != FileSystemEntityType.file ||
            suffix.isEmpty && stat.size <= 0) {
          throw const FileSystemException('File unavailable');
        }
        files.add(resolved);
        bytes += stat.size;
        version.write(
          '$suffix/${stat.size}/${stat.modified.microsecondsSinceEpoch}/${stat.changed.microsecondsSinceEpoch};',
        );
      } on FileSystemException catch (e) {
        if (suffix.isNotEmpty && e.osError?.errorCode == 2) continue;
        rethrow;
      }
    }
    return (bytes: bytes, revision: version.toString());
  }

  // SQLite can create or retire companions between stats. Require a stable
  // pair and allow one extra sample when the file set changes.
  try {
    final a = sample(), b = sample();
    if (a == b || b == sample()) return b;
  } on FileSystemException {
    return null;
  }
  return null;
}

extension ProjectDirectory on Store {
  List<Json> directory({bool includeTables = true, Json cache = const {}}) {
    final blocked = cat
        .select('SELECT pid FROM file_job')
        .map((r) => r['pid'])
        .toSet();
    return [
      for (final row in cat.select(
        'SELECT id,name,archived,recent FROM project ORDER BY recent DESC,rowid DESC',
      ))
        if (includeTables || row['archived'] == 0)
          _describeProject(
            {...row},
            blocked.contains(row['id']),
            includeTables,
            cache[row['id']],
          ),
    ];
  }

  Json _describeProject(Json info, bool blocked, bool details, Json? previous) {
    final String id = info['id'];
    final file = path(id);
    if (details) {
      final current = _storage(file);
      info['storage'] = current?.bytes;
      info['revision'] = current?.revision;
      if (!blocked &&
          current != null &&
          previous?['revision'] == current.revision &&
          previous?['recent'] == info['recent'] &&
          previous?['tables'] != null) {
        info['tables'] = previous!['tables'];
        return info;
      }
    }
    if (blocked) return {...info, 'issue': 'File recovery pending'};
    if (FileSystemEntity.typeSync(file, followLinks: false) !=
        FileSystemEntityType.file) {
      return {...info, 'issue': 'Database file unavailable'};
    }
    // Independent from size accounting. The existing schema count needs
    // only sqlite_schema on a cache miss. Never read the student's rows.
    Database? db;
    try {
      db = sqlite3.open(file, mode: OpenMode.readOnly);
      configure(db, writable: false);
      revision(db, id);
      if (details) {
        info['tables'] = db
            .select(
              "SELECT count(*) FROM sqlite_schema WHERE type='table' AND lower(substr(name,1,6))!='_orbit' AND lower(substr(name,1,7))!='sqlite_'",
            )
            .single
            .values
            .first;
      }
    } catch (_) {
      info['issue'] = 'Cannot open this database';
    } finally {
      db?.close();
    }
    return info;
  }
}
