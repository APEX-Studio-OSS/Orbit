part of 'catalog.dart';

/// Never associate work by database title or by table spelling.
extension PrivateCopies on Catalog {
  Set<String> _owners(Json s) => {
    ..._designTargets(s),
    ...Json.from(s['parkedSql'] ?? {}).keys,
    if (s['draftTarget'] != null) s['draftTarget'] as String,
    for (final v in Json.from(s['heldTargets'] ?? {}).values)
      if (v is List && v.isNotEmpty) v.first as String,
  };
  void _guardCopies(String pid) {
    path(pid);
    if (cat.select(
          "SELECT 1 FROM file_job WHERE pid=? UNION ALL SELECT 1 FROM attempt WHERE pid=? AND pending IS NOT NULL",
          [pid, pid],
        ).isNotEmpty ||
        preference('copy:$pid') != null ||
        preference('creation:$pid') != null) {
      throw const Problem(
        'Check the unresolved change before removing copies.',
      );
    }
    for (final row in cat.select(
      "SELECT value FROM preference WHERE name GLOB 'design:*' OR name GLOB 'creation:*'",
    )) {
      final Json intent = jsonDecode(row['value']);
      if (intent['pid'] == pid || intent['next']?['pid'] == pid) throw expired;
    }
  }

  Json privateScope(String pid) {
    _guardCopies(pid);
    final chats = <String>[];
    var draftCount = 0;
    for (final r in cat.select('SELECT id,state,target FROM chat')) {
      final state = readDraft(r['state']);
      if (_owners(state).contains(pid) || r['target'] == pid) {
        chats.add(digest(r.values.toList()));
        if (_designTargets(state).contains(pid)) draftCount++;
        if ((_texts(state)[pid] ?? '').isNotEmpty) draftCount++;
        draftCount += _heldFor(state, pid).length;
      }
    }
    final kept = cat.select(
      "SELECT name,value FROM preference WHERE name GLOB ?",
      ['kept:$pid:*'],
    );
    final attempts = cat
        .select(
          'SELECT count(*),max(rowid),max(day) FROM attempt WHERE pid=?',
          [pid],
        )
        .single
        .values
        .toList();
    final backup = File('$root/$pid.checkpoint').existsSync();
    return {
      'attempts': attempts.first,
      'drafts': draftCount,
      'kept': kept.length,
      'backup': backup,
      'stamp': digest([
        pid,
        attempts,
        chats,
        backup,
        for (final k in kept) digest(k.values.toList()),
      ]),
    };
  }

  List<String> _heldFor(Json state, String pid) => [
    for (final String text in state['held'] ?? const [])
      if ((state['heldTargets']?[text]?[0] ?? state['draftTarget']) == pid)
        text,
  ];

  void _eraseCopies(String pid, Json scope) {
    if (scope['stamp'] != privateScope(pid)['stamp']) throw staleChatScope;
    cat.execute('DELETE FROM attempt WHERE pid=?', [pid]);
    cat.execute('DELETE FROM preference WHERE name GLOB ?', ['kept:$pid:*']);
    cat.execute(
      "DELETE FROM preference WHERE name IN ('active','migratedProject') AND value=?",
      [pid],
    );
    for (final r in cat.select('SELECT id,state,target FROM chat')) {
      final state = readDraft(r['state']);
      final String owner = r['id'];
      if (!_owners(state).contains(pid) && r['target'] != pid) continue;
      if (creationPending(owner) ||
          cat.select(
            'SELECT 1 FROM attempt WHERE chat_id=? AND pending IS NOT NULL',
            [owner],
          ).isNotEmpty) {
        throw expired;
      }
      for (final text in _heldFor(state, pid)) {
        state['held'].remove(text);
        state['heldTargets']?.remove(text);
      }
      for (final key in ['parkedSql', 'canvases', 'sessions']) {
        state[key]?.remove(pid);
      }
      if (state['draftTarget'] == pid) {
        for (final key in composerKeys) {
          state.remove(key);
        }
      }
      final row = cat.select(
        'SELECT pid FROM attempt WHERE chat_id=? ORDER BY rowid DESC LIMIT 1',
        [owner],
      ).firstOrNull;
      final meaningfulDraft = meaningful(state);
      if (!meaningfulDraft && row == null) {
        cat.execute('DELETE FROM chat WHERE id=?', [owner]);
        prefer('closed:${digest(owner)}', '1');
      } else {
        final String other = r['target'] == pid
            ? (row?['pid'] ?? _owners(state).firstOrNull ?? '')
            : r['target'];
        if (other.isNotEmpty && state['draftTarget'] == null) {
          selectComposer(state, other);
        }
        // Invalidate autosaves carrying pre-erasure data.
        state['turn'] = uid();
        cat.execute('UPDATE chat SET state=?,target=?,has_draft=? WHERE id=?', [
          jsonEncode(state),
          other,
          meaningfulDraft ? 1 : 0,
          owner,
        ]);
      }
    }
    prefer('removed:${digest(pid)}', '1');
    final check = privateScope(pid);
    if (check['attempts'] != 0 || check['drafts'] != 0 || check['kept'] != 0) {
      throw const Problem(preservation);
    }
  }

  void removeOrphan(String pid, String stamp) => transaction(cat, () {
    if (proposal == pid ||
        cat.select('SELECT 1 FROM project WHERE id=?', [pid]).isNotEmpty ||
        File(path(pid)).existsSync()) {
      throw staleChatScope;
    }
    _eraseCopies(pid, {'stamp': stamp});
  });

  List<Json> orphanCopies() {
    final known = {
      proposal,
      '',
      for (final r in cat.select('SELECT id FROM project')) r['id'],
    };
    final private = <String, List<Json>>{};
    void collect(String pid, Json state) {
      if (known.contains(pid) || !RegExp(r'^[0-9a-f-]{36}$').hasMatch(pid)) {
        return;
      }
      final fields = private.putIfAbsent(pid, () => []);
      void add(String label, String raw) {
        fields.add({'label': label, 'value': raw});
      }

      final sql = _texts(state)[pid];
      if (sql != null) add('Unsent SQL', sql);
      for (final text in _heldFor(state, pid)) {
        add('Unsent SQL', text);
      }
      final session = state['sessions']?[pid];
      final detached = session?['detached'];
      for (final Json op in [
        ...entriesOf(state['canvases']?[pid]?['ops']),
        if (session?['editing'] != null) session['editing'],
        if (session?['blank'] != null) session['blank'],
        if (detached is List)
          for (final e in detached) e['editing'],
        if (detached is Map) detached['editing'],
      ]) {
        for (final (label, value) in recoverableFields(op)) {
          add(label, value);
        }
      }
    }

    for (final r in cat.select(
      "SELECT name,value FROM preference WHERE name GLOB 'kept:*'",
    )) {
      collect((r['name'] as String).split(':')[1], readDraft(r['value']));
    }
    for (final r in cat.select('SELECT state FROM chat WHERE has_draft=1')) {
      final draft = readDraft(r['state']);
      for (final pid in _owners(draft)) {
        collect(pid, draft);
      }
    }
    for (final r in cat.select(
      'SELECT DISTINCT pid FROM attempt WHERE pid NOT IN (SELECT id FROM project)',
    )) {
      if (!known.contains(r['pid'])) private.putIfAbsent(r['pid'], () => []);
    }
    return [
      for (final entry in private.entries)
        {'pid': entry.key, 'fields': entry.value, ...privateScope(entry.key)},
    ];
  }
}

Json readDraft(String text) {
  final raw = jsonDecode(text);
  if (raw is! Json ||
      raw['format'] != null && raw['format'] != 1 ||
      raw['sessions'] != null && raw['sessions'] is! Map ||
      raw['canvases'] != null && raw['canvases'] is! Map) {
    throw const Problem(
      'This workspace format needs recovery. Original data was preserved.',
    );
  }
  return raw;
}
