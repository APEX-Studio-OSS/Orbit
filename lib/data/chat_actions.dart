part of 'catalog.dart';

/// Chat management never opens a practice database. The scope is recomputed
/// inside BEGIN IMMEDIATE before committing an edit to a stable chat ID.
extension ChatActions on Catalog {
  Json chatScope(String id) {
    final row = cat.select(
      'SELECT target,modified,state FROM chat WHERE id=?',
      [id],
    ).firstOrNull;
    if (row == null) throw const Problem('This chat is no longer available.');
    final Json state = readDraft(row['state']);
    final attempts = cat.select(
      '''
      SELECT id,pid,pending,rolled_back,counts,sample,saved FROM attempt
      WHERE chat_id=? ORDER BY rowid''',
      [id],
    );
    if (creationPending(id) ||
        attempts.any((a) => a['pending'] != null) ||
        cat.select(
          "SELECT 1 FROM attempt a JOIN preference p ON p.name='design:'||a.id WHERE a.chat_id=? LIMIT 1",
          [id],
        ).isNotEmpty) {
      throw const Problem(
        'A change is unresolved. Reopen this chat and its original database to complete recovery first.',
      );
    }
    final first = cat
        .select(
          '''
      SELECT sql,db_name FROM attempt WHERE chat_id=? AND pending IS NULL
        AND rolled_back=0 AND counts=1 AND (sample=0 OR saved=1)
        ORDER BY rowid LIMIT 1''',
          [id],
        )
        .firstOrNull;
    final names = <String, String>{
      for (final p in cat.select('SELECT id,name FROM project'))
        p['id']: p['name'],
    };
    final title = _heading(
      state,
      first?['sql'],
      first?['db_name'] ?? names[row['target']],
      names,
    );
    final drafts = _texts(state);
    var count = drafts.values.where((t) => t.trim().isNotEmpty).length;
    for (final String held in state['held'] ?? const []) {
      final target = state['heldTargets']?[held]?[0] ?? state['draftTarget'];
      if (held.trim().isNotEmpty && drafts[target] != held) count++;
    }
    return {
      'title': title,
      'drafts': count,
      'results': first != null,
      'unsentOnly': first == null && count > 0,
      'design': _designTargets(state).isNotEmpty,
      'stamp': digest([
        id,
        title,
        row['target'],
        row['modified'],
        row['state'],
        for (final a in attempts) a.values.toList(),
      ]),
    };
  }

  void _requireScope(String id, String stamp) {
    if (chatScope(id)['stamp'] != stamp) throw staleChatScope;
  }

  String renameChat(String id, String stamp, String input) =>
      transaction(cat, () {
        _requireScope(id, stamp);
        final title = projectName(input);
        final state = chatState(id)
          ..['customTitle'] = title
          ..['titleEdited'] = true;
        cat.execute('UPDATE chat SET state=? WHERE id=?', [
          jsonEncode(state),
          id,
        ]);
        return title;
      });

  Set<String> _designTargets(Json state) => {
    ...Json.from(state['canvases'] ?? {}).keys,
    for (final e in Json.from(state['sessions'] ?? {}).entries)
      if (e.value['editing'] != null ||
          e.value['detached'] != null ||
          e.value['blank'] != null ||
          (e.value['undo'] as Map?)?.isNotEmpty == true)
        e.key,
  };

  Json deleteChat(
    String id,
    String stamp, {
    bool retain = true,
  }) => transaction(cat, () {
    _requireScope(id, stamp);
    final state = chatState(id);
    final kept = <String, dynamic>{};
    // Design edits have their own lifetime. Keep every original row, schema
    // guard, operation ID and unfinished form, without the SQL handoff.
    if (retain) {
      for (final pid in _designTargets(state)) {
        final next = uid();
        final Json? draft = state['canvases']?[pid],
            session = state['sessions']?[pid];
        if (draft != null) {
          if (draft['pid'] != pid || draft['chat'] != id) {
            throw const Problem(
              'This Design draft needs recovery. Open it in its original database first.',
            );
          }
          draft['chat'] = next;
          draft['token'] = uid();
        }
        final Json? origin = session?['origin'];
        if (origin != null) {
          if (origin['pid'] != pid ||
              origin['chat'] != id ||
              draft != null &&
                  (origin['revision'] != draft['revision'] ||
                      origin['schema'] != draft['schema'])) {
            throw const Problem(
              'This history has a different owner. Review it before deleting this chat.',
            );
          }
          origin['chat'] = next;
          origin['token'] = draft?['token'] ?? uid();
        }
        session?.remove('fromComposer');
        final ops = (draft?['ops'] as List?) ?? const [];
        final creation = ops
            .where(
              (op) => op['kind'] == 'create' && op['id'] == session?['table'],
            )
            .firstOrNull;
        final String? table =
            creation?['table'] ??
            session?['blank']?['table'] ??
            session?['table'] ??
            ops.firstOrNull?['table'];
        final info = <String, dynamic>{
          'id': next,
          'date': DateTime.now().microsecondsSinceEpoch,
          'table': table == null || table.trim().isEmpty ? null : table,
        };
        prefer(
          'kept:$pid:$next',
          jsonEncode({
            'info': info,
            if (draft != null) 'canvases': {pid: draft},
            if (session != null) 'sessions': {pid: session},
          }),
        );
        kept[pid] = info;
      }
    }
    // Keep technical rollback evidence outside conversation history.
    // Pending rows were excluded under the same lock. Activity is already
    // counted by the completion triggers. Deletion has no activity trigger.
    cat.execute(
      'UPDATE attempt SET chat_id=NULL,sql=NULL,db_name=NULL,saved=0 WHERE chat_id=? AND rolled_back=1',
      [id],
    );
    cat.execute(
      'DELETE FROM attempt WHERE chat_id=? AND pending IS NULL AND rolled_back=0',
      [id],
    );
    cat.execute('DELETE FROM chat WHERE id=?', [id]);
    if (cat.updatedRows != 1) {
      throw const Problem('Could not remove this chat.');
    }
    prefer('closed:${digest(id)}', '1');
    return kept;
  });

  List<Json> pendingDesigns(String pid) {
    if (pid.isEmpty) return [];
    final list = <Json>[];
    for (final row in cat.select(
      "SELECT id,modified,state FROM chat WHERE id<>? AND has_draft=1 AND instr(state,?)>0 ORDER BY modified DESC",
      [chatId ?? '', pid],
    )) {
      final state = readDraft(row['state']);
      if (!_designTargets(state).contains(pid)) continue;
      final session = state['sessions']?[pid];
      final ops = entriesOf(state['canvases']?[pid]?['ops']);
      final String? table =
          session?['table'] ??
          (ops.isEmpty ? null : ownerOf(ops.first)) ??
          (session?['undo'] as Map?)?.keys.firstOrNull;
      final String? label =
          ops
              .where((o) => o['kind'] == 'create' && o['id'] == table)
              .firstOrNull?['table'] ??
          table;
      final ResumeTarget target = (
        kind: ResumeKind.design,
        chat: row['id'],
        database: pid,
        table: table,
        stamp: digest(row['state']),
      );
      list.add({
        'id': row['id'],
        'date': row['modified'],
        'table': label != null && !RegExp(r'^[a-f0-9-]{36}$').hasMatch(label)
            ? label
            : null,
        'target': target,
      });
    }
    return list;
  }

  void resumeOwned(ResumeTarget target) => transaction(cat, () {
    final pid = target.database;
    if (target.kind != ResumeKind.design ||
        (preference('active') ?? proposal) != pid ||
        creationPending(target.chat)) {
      throw staleChatScope;
    }
    final state = chatState(target.chat);
    if (digest(jsonEncode(state)) != target.stamp ||
        !_designTargets(state).contains(pid) ||
        cat.select(
          'SELECT 1 FROM attempt WHERE chat_id=? AND pending IS NOT NULL',
          [target.chat],
        ).isNotEmpty) {
      throw staleChatScope;
    }
    selectComposer(state, pid);
    state['design'] = true;
    state['turn'] = uid();
    if (target.table != null) {
      final Json sessions = state['sessions'] ??= <String, dynamic>{};
      final Json session = sessions[pid] ??= <String, dynamic>{};
      session['table'] = target.table;
    }
    cat.execute('UPDATE chat SET target=?,state=? WHERE id=?', [
      pid,
      jsonEncode(state),
      target.chat,
    ]);
  });

  List<Json> retainedDesigns(String pid) => [
    for (final row in cat.select(
      "SELECT value FROM preference WHERE name GLOB ? ORDER BY rowid DESC",
      ['kept:$pid:*'],
    ))
      Json.from(jsonDecode(row['value'])['info']),
  ];

  /// Restore into a dedicated Design draft, leaving the open chat untouched.
  void resumeDesign(String pid, String id) => transaction(cat, () {
    final key = 'kept:$pid:$id';
    final stored = preference(key);
    if (stored == null ||
        proposal != pid &&
            (preference('active') != pid ||
                cat.select('SELECT 1 FROM project WHERE id=? AND archived=0', [
                  pid,
                ]).isEmpty)) {
      throw const Problem(
        'Reopen the original database and choose this design again.',
      );
    }
    final Json state = jsonDecode(stored);
    if (state.remove('info')['id'] != id || !meaningful(state)) {
      throw const Problem('This design needs recovery.');
    }
    // Legacy kept records may have an unprovable origin. Keep those read-only.
    final origin = state['sessions']?[pid]?['origin'];
    if (origin != null && (origin['pid'] != pid || origin['chat'] != id)) {
      state['sessions'][pid]['recoveryOnly'] = true;
    }
    state['design'] = true;
    cat.execute(
      'INSERT INTO chat(id,target,state,modified,has_draft) VALUES(?,?,?,?,1)',
      [id, pid, jsonEncode(state), DateTime.now().microsecondsSinceEpoch],
    );
    cat.execute('DELETE FROM preference WHERE name=?', [key]);
  });
}
