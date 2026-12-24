part of 'catalog.dart';

// The rollback journal is the recovery point. Keep v2 intact until the new
// tables, original row IDs, draft targets and day totals all validate.
void migrateChats(Database db, String root, {void Function()? beforePublish}) {
  transaction(db, () {
    if (db.userVersion != 2) return;
    if (db.select('PRAGMA integrity_check').single.values.single != 'ok' ||
        db.select('PRAGMA foreign_key_check').isNotEmpty) {
      throw const Problem(preservation);
    }
    for (final row in db.select(
      'SELECT id FROM project WHERE id NOT IN (SELECT pid FROM file_job)',
    )) {
      final String id = row['id'];
      final path = studentPath(root, id);
      if (!File(path).existsSync()) {
        continue; // Keep history readable, never recreate.
      }
      final student = sqlite3.open(path, mode: OpenMode.readWrite);
      try {
        configure(student);
        transaction(student, () => verifyChain(student, id));
      } finally {
        student.close();
      }
    }
    db.execute('''
 CREATE TABLE chat(id TEXT PRIMARY KEY, target TEXT NOT NULL, state TEXT NOT NULL DEFAULT '{}',
   modified INTEGER NOT NULL, has_draft INTEGER NOT NULL DEFAULT 0);
 CREATE INDEX recent_chats ON chat(modified DESC);
 CREATE TABLE activity(day TEXT PRIMARY KEY, total INTEGER NOT NULL);
 ALTER TABLE attempt RENAME TO old_attempt;
 CREATE TABLE attempt(id TEXT PRIMARY KEY,pid TEXT NOT NULL,sql TEXT,outcome TEXT,day TEXT,
  sample INTEGER DEFAULT 0,saved INTEGER DEFAULT 0,pending TEXT,base_rev INTEGER,
  rolled_back INTEGER NOT NULL DEFAULT 0,chat_id TEXT,db_name TEXT,counts INTEGER NOT NULL DEFAULT 1);
 INSERT INTO attempt(rowid,id,pid,sql,outcome,day,sample,saved,pending,base_rev,rolled_back,chat_id,db_name)
 SELECT a.rowid,a.id,a.pid,a.sql,a.outcome,a.day,a.sample,a.saved,a.pending,a.base_rev,a.rolled_back,
 CASE WHEN a.sample=0 OR a.saved=1 THEN a.pid END,p.name FROM old_attempt a JOIN project p ON a.pid=p.id;
 ''');
    if (db
            .select(
              'SELECT (SELECT count(*) FROM old_attempt)=(SELECT count(*) FROM attempt)',
            )
            .single
            .values
            .single !=
        1) {
      throw const Problem(preservation);
    }
    for (final p in db.select('SELECT * FROM project')) {
      final Json state = jsonDecode(p['state']);
      final String id = p['id'];
      final draft = splitDraft(state, id);
      if (meaningful(draft) ||
          db.select('SELECT 1 FROM attempt WHERE chat_id=? LIMIT 1', [
            id,
          ]).isNotEmpty) {
        db.execute('INSERT INTO chat VALUES(?,?,?,?,?)', [
          id,
          id,
          jsonEncode(draft),
          p['recent'] ?? 0,
          meaningful(draft) ? 1 : 0,
        ]);
      }
      db.execute('UPDATE project SET state=? WHERE id=?', [
        jsonEncode(state),
        id,
      ]);
    }
    db.execute('''
 DROP TABLE old_attempt;
 CREATE INDEX by_project ON attempt(pid);
 CREATE INDEX by_chat ON attempt(chat_id);
 INSERT INTO activity SELECT day,count(*) FROM attempt WHERE sample=0 AND rolled_back=0 AND pending IS NULL GROUP BY day;
 CREATE TRIGGER count_attempt AFTER INSERT ON attempt
 WHEN NEW.pending IS NULL AND NEW.sample=0 AND NEW.rolled_back=0 AND NEW.counts=1
 BEGIN
 INSERT INTO activity VALUES(NEW.day,1) ON CONFLICT(day) DO UPDATE SET total=total+1;
 END;
 CREATE TRIGGER count_receipt AFTER UPDATE OF pending ON attempt
 WHEN OLD.pending IS NOT NULL AND NEW.pending IS NULL AND NEW.sample=0 AND NEW.rolled_back=0 AND NEW.counts=1
 BEGIN
 INSERT INTO activity VALUES(NEW.day,1) ON CONFLICT(day) DO UPDATE SET total=total+1;
 END;
 ''');
    beforePublish?.call();
    db.userVersion = 3;
  });
}

String studentPath(String root, String id) {
  if (!RegExp(r'^[0-9a-f-]{36}$').hasMatch(id)) {
    throw const Problem('Invalid database identity.');
  }
  return '$root/$id.sqlite';
}

bool meaningful(Json state) =>
    (state['parkedSql'] as Map?)?.values.any(
          (v) => (v['draft'] as String? ?? '').trim().isNotEmpty,
        ) ==
        true ||
    (state['sessions'] as Map?)?.values.any(
          (s) =>
              s['editing'] != null ||
              s['detached'] != null ||
              (s['undo'] as Map?)?.isNotEmpty == true,
        ) ==
        true ||
    (state['canvases'] as Map?)?.isNotEmpty == true ||
    (state['draft'] as String? ?? '').trim().isNotEmpty ||
    (state['held'] as List?)?.isNotEmpty == true;
Json splitDraft(Json state, String id) {
  final chat = <String, dynamic>{};
  for (final key in [
    'format',
    'title',
    'customTitle',
    'titleEdited',
    'parkedSql',
    'draft',
    'start',
    'end',
    'held',
    'heldTargets',
    'canvases',
    'deliveryScope',
    'sessions',
    'delivery',
    'turn',
    'design',
    'draftTarget',
    'draftName',
    'scroll',
    'feedOffsets',
  ]) {
    if (state.containsKey(key)) chat[key] = state.remove(key);
  }
  if (meaningful(chat)) chat['draftTarget'] ??= id;
  state.remove('design');
  return chat;
}
