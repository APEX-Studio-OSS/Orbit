part of 'store.dart';

// The same schema initializes the private planning connection and the real
// file. Neither catalog commands nor validation need to publish a project.
void _initialize(Database db, String id) {
  db.execute(
    'CREATE TABLE _orbit_identity(id TEXT PRIMARY KEY, rev INTEGER NOT NULL); CREATE TABLE _orbit_receipts(id TEXT PRIMARY KEY,rev INTEGER UNIQUE,signature TEXT NOT NULL);',
  );
  db.execute('INSERT INTO _orbit_identity VALUES(?,0)', [id]);
}

extension FirstTarget on Store {
  String preferenceName(String id) =>
      cat.select('SELECT name FROM project WHERE id=?', [id]).single['name'];

  T _inspectTarget<T>(String id, T Function(Database) use) {
    if (proposal != id) return withDb(id, use);
    final memory = sqlite3.openInMemory();
    try {
      configure(memory);
      _initialize(memory, id);
      return use(memory);
    } finally {
      memory.close();
    }
  }
}
