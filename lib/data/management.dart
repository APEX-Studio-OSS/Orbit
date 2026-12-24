part of 'store.dart';

extension Management on Store {
  void ensureTarget(String pid) {
    if (chatId != null && preference('closed:${digest(chatId)}') != null) {
      throw staleChatScope;
    }
    final chat = cat.select('SELECT target FROM chat WHERE id=?', [
      chatId,
    ]).firstOrNull;
    if (proposal == pid && (chat == null || chat['target'] == pid)) return;
    if (preference('active') != pid ||
        chat != null && chat['target'] != pid ||
        cat.select('SELECT 1 FROM project WHERE id=? AND archived=0', [
          pid,
        ]).isEmpty) {
      throw const Problem('The database changed. Choose a database first.');
    }
  }

  Json resolveName(String name) {
    final target = projects()
        .where(
          (p) =>
              p['archived'] == 0 &&
              p['name'].toString().toLowerCase() == name.toLowerCase(),
        )
        .firstOrNull;
    if (target == null) {
      throw const Problem('Unknown or archived database. Try SHOW DATABASES.');
    }
    return target;
  }

  // Both GUI and USE validate the destination before changing any context.
  void switchTo(String previous, String next, {String? sql, String? attempt}) {
    final target = projects()
        .where((p) => p['id'] == next && p['archived'] == 0)
        .firstOrNull;
    if (target == null) throw const Problem('Choose an available database.');
    withDb(next, (db) {
      recover(db, next);
      validate(db);
    });
    transaction(
      cat,
      () => _recordSwitch(
        previous,
        next,
        target['name'],
        sql: sql,
        attempt: attempt,
      ),
    );
  }

  // The picker calls this only after loading the destination successfully.
  // SQL USE and the picker share the same history and activation transaction.
  void _recordSwitch(
    String previous,
    String next,
    String name, {
    String? sql,
    String? attempt,
  }) {
    final owner = chatId;
    if (owner != null && preference('closed:${digest(owner)}') != null) {
      throw staleChatScope;
    }
    if (owner != null &&
        (creationPending(owner) ||
            cat.select(
              'SELECT 1 FROM attempt WHERE chat_id=? AND pending IS NOT NULL',
              [owner],
            ).isNotEmpty)) {
      throw const Problem(
        'Check the result of the pending change before switching.',
      );
    }
    activate(next);
    final savedChat =
        chatId != null &&
        cat.select('SELECT 1 FROM chat WHERE id=?', [chatId]).isNotEmpty;
    if (previous.isNotEmpty && previous != next && savedChat || sql != null) {
      record(
        next,
        Attempt(
          attempt ?? uid(),
          sql ?? '',
          kind: sql == null ? 'switch' : 'sql',
          originId: sql == null ? null : previous,
          originName: sql == null
              ? null
              : cat.select('SELECT name FROM project WHERE id=?', [
                  previous,
                ]).firstOrNull?['name'],
          summary: 'Switched to $name',
        ),
        counts: sql != null,
      );
    } else if (chatId != null) {
      cat.execute('UPDATE chat SET target=? WHERE id=?', [next, chatId]);
    }
    // Both selection paths move the matching composer in the same catalog
    // transaction as the active ID. Only a submitted USE consumes its text.
    if (owner != null && (savedChat || sql != null)) {
      if (sql != null && attempt != null) {
        clearRun(owner, previous, sql, attempt);
      }
      final draft = chatState(owner);
      selectComposer(draft, next);
      cat.execute('UPDATE chat SET target=?,state=?,has_draft=? WHERE id=?', [
        next,
        jsonEncode(draft),
        meaningful(draft) ? 1 : 0,
        owner,
      ]);
    }
  }

  Object command(
    String pid,
    String sql,
    String id,
    CatalogCommand action,
    Database db,
  ) {
    Grid result;
    switch (action.kind) {
      case CommandKind.create:
        unique(action.name!);
        return action;
      case CommandKind.use:
        final destination = resolveName(action.name!);
        switchTo(pid, destination['id'], sql: sql, attempt: id);
        return action;
      case CommandKind.databases:
        final list = projects()
            .where((p) => p['archived'] == 0 && p['bytes'] > 0)
            .toList();
        result = Grid(
          ['Database', 'Active'],
          [
            for (final p in list.take(100))
              [p['name'], p['id'] == pid ? 'Yes' : ''],
          ],
          list.length > 100,
        );
      case CommandKind.active:
        result = Grid(
          ['Database'],
          [
            [pid == proposal ? null : preferenceName(pid)],
          ],
        );
      case CommandKind.tables:
        result = Grid(
          ['Table'],
          [
            for (final t in schema(db)) [t.name],
          ],
        );
      case CommandKind.describe:
        final table = schema(db)
            .where((t) => t.name.toLowerCase() == action.name!.toLowerCase())
            .firstOrNull;
        if (table == null) throw Problem('no such table: ${action.name!}');
        final info = db.select('PRAGMA table_info(${identifier(table.name)})');
        result = Grid(
          ['Column', 'Type', 'Key', 'Nullable', 'Default', 'References'],
          [
            for (final (i, f) in table.fields.indexed)
              [
                f.name,
                f.type,
                f.key
                    ? 'PK'
                    : f.unique
                    ? 'Unique'
                    : '',
                f.required || f.autoKey ? 'No' : 'Yes',
                info[i]['dflt_value'],
                if (f.parent == null) null else '${f.parent}.${f.reference}',
              ],
          ],
        );
    }
    final answer = Attempt(id, sql, result: result);
    record(pid, answer);
    return answer;
  }

  String createReviewed(
    String pid,
    String sql,
    String attempt, {
    bool fromComposer = false,
    String? turn,
  }) {
    ensureTarget(pid);
    final request = CatalogCommand.parse(sql);
    if (request?.kind != CommandKind.create ||
        cat.select('SELECT id FROM attempt WHERE id=?', [attempt]).isNotEmpty) {
      throw const Problem('Check the database name.');
    }
    final name = request!.name!;
    return create(
      name,
      select: false,
      published: (created) {
        ensureTarget(pid);
        if (fromComposer) expectRun(pid, sql, turn);
        if (chatId != null) trackRun(attempt, pid, sql);
        prefer(
          'creation:$created',
          jsonEncode({
            'owner': chatId,
            'id': attempt,
            'pid': pid,
            'sql': sql,
            'name': name,
          }),
        );
      },
    );
  }
}
