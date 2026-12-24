part of 'catalog.dart';

extension Conversations on Catalog {
  void touchChat(String chat, String target) {
    cat.execute(
      '''INSERT INTO chat(id,target,modified) VALUES(?,?,?)
 ON CONFLICT(id) DO UPDATE SET target=excluded.target,modified=excluded.modified''',
      [chat, target, DateTime.now().microsecondsSinceEpoch],
    );
  }

  void saveWorkspace(String pid, Json state) {
    final layout = Json.from(state);
    final draft = splitDraft(layout, pid);
    readDraft(jsonEncode(draft));
    transaction(cat, () {
      if (preference('closed:${digest(chatId)}') != null) throw staleChatScope;
      if (_owners(
        draft,
      ).any((p) => preference('removed:${digest(p)}') != null)) {
        throw staleChatScope;
      }
      final stored = chatState(chatId!);
      // An autosave never owns the title. Only the rename transaction can edit it.
      for (final key in ['customTitle', 'title', 'titleEdited']) {
        if (stored.containsKey(key)) draft[key] = stored[key];
      }
      if (creationPending(chatId!) ||
          stored['turn'] != null && stored['turn'] != draft['turn'] ||
          cat.select(
            'SELECT 1 FROM attempt WHERE chat_id=? AND pending IS NOT NULL',
            [chatId],
          ).isNotEmpty) {
        throw const Problem(
          'Reopen this chat to reconcile its last operation.',
        );
      }
      if (pid == proposal) {
        if (layout.isNotEmpty) prefer('firstLayout', jsonEncode(layout));
      } else if (pid.isNotEmpty) {
        cat.execute('UPDATE project SET state=? WHERE id=?', [
          jsonEncode(layout),
          pid,
        ]);
      }
      final id = chatId!;
      if (!meaningful(draft) &&
          cat.select('SELECT 1 FROM attempt WHERE chat_id=? LIMIT 1', [
            id,
          ]).isEmpty) {
        cat.execute('DELETE FROM chat WHERE id=?', [id]);
        beforeWorkspaceCommit?.call();
        return;
      }
      final before = cat.select('SELECT state,target FROM chat WHERE id=?', [
        id,
      ]).firstOrNull;
      if (before != null && before['state'] == jsonEncode(draft)) return;
      // Navigating, selecting text and deriving a heading are not new messages.
      if (before == null || _content(stored) != _content(draft)) {
        // Only switchTo or a completed operation may change an existing target.
        // A delayed save from before USE can still update the original draft.
        touchChat(id, before?['target'] ?? pid);
      }
      cat.execute('UPDATE chat SET state=?,has_draft=? WHERE id=?', [
        jsonEncode(draft),
        meaningful(draft) ? 1 : 0,
        id,
      ]);
      beforeWorkspaceCommit?.call();
    });
  }

  String _content(Json state) => jsonEncode([
    state['title'],
    state['customTitle'],
    state['held'],
    state['canvases'],
    for (final s in (state['sessions'] as Map? ?? {}).values)
      if (s['editing'] != null) s['editing'],
    _texts(state),
  ]);

  Map<String, String> _texts(Json state) {
    final byId = <String, String>{
      for (final e in (state['parkedSql'] as Map? ?? {}).entries)
        e.key: e.value['draft'] ?? '',
      if ((state['draft'] ?? '') != '')
        state['draftTarget'] ?? '': state['draft'],
    };
    return {for (final key in byId.keys.toList()..sort()) key: byId[key]!};
  }

  String _heading(
    Json state,
    String? sql,
    String? database,
    Map<String, String> names,
  ) {
    final String? owner = state['customTitle'] ?? state['title'];
    // Derive generated headings on read, including search. The stored
    // title is never rewritten. Manual and ambiguous legacy titles win.
    if (owner != null && owner.trim().isNotEmpty) {
      if (state['customTitle'] != null || state['titleEdited'] == true) {
        return owner;
      }
      final legacy = RegExp(
        r'^(?:Draft|New [Cc]hat|SQL [Qq]uery|(?:CREATE|SELECT|ALTER|INSERT|DELETE|UPDATE|DROP|USE|DESCRIBE|SHOW) (?:query|· .+))$',
      ).hasMatch(owner);
      if (!legacy && state['titleEdited'] != false) return owner;
    }
    if (sql != null) return chatTitle(sql, database: database);
    final drafts = _texts(state);
    if (drafts.isNotEmpty) {
      final entry = drafts.entries.first;
      return chatTitle(entry.value, database: names[entry.key] ?? database);
    }
    for (final entry in (state['canvases'] as Map? ?? {}).entries) {
      final ops = entry.value['ops'] as List?;
      if (ops == null || ops.isEmpty) continue;
      final String name = (ops.first['table'] ?? '').trim();
      try {
        identifier(name);
      } on Problem {
        return 'Design In ${names[entry.key] ?? "A Database"}';
      }
      return ops.first['kind'] == 'create'
          ? 'Create $name Table'
          : 'Edit $name Table';
    }
    if ((state['sessions'] as Map?)?.values.any(
          (s) => s['editing'] != null || s['detached'] != null,
        ) ==
        true) {
      return 'Unfinished Design';
    }
    if ((state['held'] as List?)?.isNotEmpty == true) {
      return 'Unsent Statements';
    }
    return database == null || database.toLowerCase() == "sql"
        ? 'SQL History'
        : 'Query In $database';
  }

  List<Json> recent({
    String search = '',
    int offset = 0,
    Json? after,
    bool Function()? cancelled,
    SearchRead? metrics,
  }) {
    final term = search.toLowerCase().trim();
    void check() {
      if (cancelled?.call() == true) {
        throw const Problem('Search cancelled.', 9);
      }
    }

    check();
    // Private catalog only. Student connections never register this callback.
    // SQLite EXISTS stops at the first hit, including in very long chats.
    if (term.isNotEmpty) {
      cat.createFunction(
        functionName: 'orbit_contains',
        function: (args) {
          final String sql = args.first as String? ?? '';
          metrics?.read(sql);
          return cancelled?.call() == true || sql.toLowerCase().contains(term)
              ? 1
              : 0;
        },
      );
    }
    metrics?.queries++;
    final names = <String, String>{
      for (final r in cat.select('SELECT id,name FROM project'))
        r['id']: r['name'],
    };
    final result = <Json>[];
    var skip = after == null && term.isNotEmpty ? offset : 0;
    String boundary = after == null ? '' : 'AND (c.modified,c.rowid)<(?,?)';
    final statement = cat.prepare('''
      SELECT c.id,c.rowid AS seq,c.target,c.modified,c.has_draft,c.state,a.sql,a.db_name,a.rowid AS first_id
      FROM chat c LEFT JOIN attempt a ON a.rowid=(
        SELECT rowid FROM attempt WHERE chat_id=c.id AND $_eligible ORDER BY rowid LIMIT 1)
      WHERE (c.has_draft=1 OR a.rowid IS NOT NULL OR EXISTS(
        SELECT 1 FROM attempt WHERE chat_id=c.id AND (pending IS NOT NULL OR rolled_back=1 OR saved=1)))
      $boundary ORDER BY c.modified DESC,c.rowid DESC LIMIT -1 OFFSET ?''');
    try {
      metrics?.queries++;
      final stream = statement.selectCursor([
        if (after != null) ...[after['modified'], after['seq']],
        if (after == null && term.isEmpty) offset else 0,
      ]);
      var exhausted = false;
      while (!exhausted && result.length < 40) {
        final batch = <Json>[];
        final hits = <String>{};
        final pending = <Object?>[];
        while (batch.length < 40) {
          check();
          if (!stream.moveNext()) {
            exhausted = true;
            break;
          }
          final row = stream.current;
          final String id = row['id'];
          final String? database = row['db_name'] ?? names[row['target']];
          metrics?.read(row['state']);
          final Json state = jsonDecode(row['state']);
          final title = _heading(state, row['sql'], database, names);
          if (row['sql'] != null) metrics?.read(row['sql']);
          bool matches(String text) => text.toLowerCase().contains(term);
          if (term.isEmpty ||
              matches(title) ||
              _texts(state).values.any(matches) ||
              matches(row['sql'] ?? '')) {
            hits.add(id);
          } else if (row['first_id'] != null) {
            pending.addAll([id, row['first_id']]);
          }
          batch.add({
            'id': id,
            'target': row['target'],
            'modified': row['modified'],
            'seq': row['seq'],
            'title': title,
            'database': database,
            'draft': row['has_draft'] == 1,
          });
        }
        // Stream in ownership order. Only IDs and the first eligible rowid
        // travel back to SQLite. Never fetch results or repeat the first SQL.
        if (pending.isNotEmpty) {
          final slots = List.filled(pending.length ~/ 2, '(?,?)').join(',');
          final tail = cat.prepare('''
            WITH wanted(owner,first_id) AS (VALUES $slots)
            SELECT owner FROM wanted WHERE EXISTS(
              SELECT 1 FROM attempt a INDEXED BY by_chat
              WHERE a.chat_id=wanted.owner AND a.rowid>wanted.first_id AND $_eligible
                AND orbit_contains(a.sql))''');
          try {
            metrics?.queries++;
            final cursor = tail.selectCursor(pending);
            while (cursor.moveNext()) {
              check();
              hits.add(cursor.current['owner']);
            }
          } finally {
            tail.close();
          }
        }
        for (final item in batch) {
          if (hits.contains(item['id']) && skip-- <= 0) result.add(item);
          if (result.length == 40) break;
        }
      }
      check();
      return result;
    } finally {
      statement.close();
    }
  }

  static const _eligible =
      'pending IS NULL AND rolled_back=0 AND counts=1 AND (sample=0 OR saved=1)';
  Map<String, int> activity() => {
    for (final r in cat.select('SELECT * FROM activity ORDER BY day'))
      r['day']: r['total'],
  };
}

class SearchRead {
  int queries = 0, rows = 0, bytes = 0;
  void read(String text) {
    rows++;
    bytes += utf8.encode(text).length;
  }
}
