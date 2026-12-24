part of 'catalog.dart';

enum CapacityCause { practice, shared, device, readOnly, unknown }

class PageUsage {
  final int size, used, limit;
  const PageUsage(this.size, this.used, this.limit);
  factory PageUsage.inspect(Database db) {
    int pragma(String name) =>
        db.select('PRAGMA $name').single.values.single as int;
    return PageUsage(
      pragma('page_size'),
      pragma('page_count') - pragma('freelist_count'),
      pragma('max_page_count'),
    );
  }
  bool get nearLimit => used * 10 >= limit * 9;
  int get maxBytes => size * limit;
}

Problem storageFailure(Database db) {
  try {
    final pages = PageUsage.inspect(db);
    if (pages.nearLimit) {
      final shared = db
          .select("SELECT 1 FROM sqlite_schema WHERE name='preference'")
          .isNotEmpty;
      return Problem(
        shared
            ? 'The shared workspace limit is near. Free space by removing unneeded chats.'
            : 'This practice database is near its limit. Review its rows and tables before retrying.',
        13,
      );
    }
  } catch (_) {
    // Original failure is still actionable if diagnostics also fail.
  }
  return const Problem(
    'Could not allocate storage. Review workspace limits and available device space.',
    13,
  );
}

class WorkspaceStorage {
  final PageUsage shared;
  final Map<String, PageUsage?> practices;
  final int databases, catalog, drafts, photos, checkpoints, temporary, unknown;
  final bool unresolved;
  final List<Json> orphans;
  const WorkspaceStorage(
    this.shared,
    this.practices,
    this.databases,
    this.catalog,
    this.drafts,
    this.photos,
    this.checkpoints,
    this.temporary,
    this.unknown,
    this.unresolved,
    this.orphans,
  );
}

extension Storage on Catalog {
  bool get unresolved => cat.select("""
    SELECT 1 FROM attempt WHERE pending IS NOT NULL UNION ALL SELECT 1 FROM file_job
    UNION ALL SELECT 1 FROM preference WHERE name GLOB 'design:*' OR name GLOB 'creation:*' OR name GLOB 'sql:*' OR name GLOB 'copy:*' LIMIT 1
    """).isNotEmpty;

  WorkspaceStorage inventory() {
    final live = <String, PageUsage?>{};
    var databases = 0, catalog = 0, backups = 0, temporary = 0, unknown = 0;
    for (final p in projects()) {
      final String id = p['id'];
      try {
        final db = open(id);
        try {
          live[id] = PageUsage.inspect(db);
        } finally {
          db.close();
        }
      } catch (_) {
        live[id] = null;
        unknown++;
      }
    }
    for (final item in Directory(root).listSync(followLinks: false)) {
      final name = item.uri.pathSegments.last;
      if (item is! File) {
        unknown++;
        continue;
      }
      try {
        final size = item.lengthSync();
        if (name == 'catalog.db') {
          catalog = size;
        } else if (name.endsWith('.sqlite') &&
            live.containsKey(name.split('.').first)) {
          databases += size;
        } else if (name.endsWith('.checkpoint')) {
          backups += size;
        } else if (name.endsWith('.tmp') ||
            name.endsWith('.staging') ||
            RegExp(r'-(journal|shm|wal)$').hasMatch(name)) {
          temporary += size;
        } else {
          unknown++;
        }
      } on FileSystemException {
        unknown++;
      }
    }
    int bytes(String query) =>
        cat.select(query).single.values.single as int? ?? 0;
    final drafts =
        bytes(
          'SELECT sum(length(CAST(state AS BLOB))) FROM chat WHERE has_draft=1',
        ) +
        bytes(
          "SELECT sum(length(CAST(value AS BLOB))) FROM preference WHERE name GLOB 'kept:*'",
        );
    final photos = bytes(
      "SELECT length(CAST(value AS BLOB)) FROM preference WHERE name='avatar' UNION ALL SELECT 0 LIMIT 1",
    );
    return WorkspaceStorage(
      PageUsage.inspect(cat),
      live,
      databases,
      catalog,
      drafts,
      photos,
      backups,
      temporary,
      unknown,
      unresolved,
      orphanCopies(),
    );
  }

  /// Only a published catalog intent can own a temporary copy. A partial
  /// SQLite file or companion is preserved for recovery without replay.
  void reconcileCopy(Database db, String pid) {
    final encoded = preference('copy:$pid');
    if (encoded == null) return;
    final Json job = jsonDecode(encoded);
    final String token = job['token'];
    path(token);
    final temp = File('$root/$pid.checkpoint.$token.tmp');
    if (_sidecars(temp) || job['revision'] != revision(db, pid)) {
      throw const Problem(preservation);
    }
    if (temp.existsSync()) {
      _verifyFile(temp, pid, job['revision']);
      verifyChain(db, pid);
      temp.deleteSync();
    }
    cat.execute('DELETE FROM preference WHERE name=? AND value=?', [
      'copy:$pid',
      encoded,
    ]);
  }

  /// Only retire a verified checkpoint after receipt reconciliation. An
  /// unknown file, an open journal or a diverged chain needs investigation.
  void retireCheckpoint(Database db, String pid) {
    final copy = File('$root/$pid.checkpoint');
    if (!copy.existsSync() || _sidecars(copy) || unresolved) return;
    _verifyFile(copy, pid);
    final old = sqlite3.open(copy.path, mode: OpenMode.readOnly);
    try {
      configure(old, writable: false);
      verifyChain(old, pid);
      final before = revision(old, pid);
      if (before > revision(db, pid)) throw const Problem(preservation);
      if (before > 0) {
        final receipt = old.select(
          'SELECT id,signature FROM _orbit_receipts WHERE rev=?',
          [before],
        ).single;
        if (db.select(
          'SELECT 1 FROM _orbit_receipts WHERE rev=? AND id=? AND signature=?',
          [before, ...receipt.values],
        ).isEmpty) {
          throw const Problem(preservation);
        }
      }
    } finally {
      old.close();
    }
    if (!_sidecars(copy) && !unresolved) {
      copy.deleteSync();
    }
  }
}
