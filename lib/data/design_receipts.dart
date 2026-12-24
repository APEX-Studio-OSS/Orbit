part of 'catalog.dart';

extension DesignReceipts on Catalog {
  bool creationPending(String owner) => cat
      .select("SELECT value FROM preference WHERE name LIKE 'creation:%'")
      .any((row) => jsonDecode(row['value'])['owner'] == owner);

  Json chatState(String id) {
    final value = cat.select('SELECT state FROM chat WHERE id=?', [
      id,
    ]).firstOrNull?['state'];
    return value == null ? {} : readDraft(value);
  }

  // Associate a chat submission with its exact unsent revision before the
  // student transaction commits. Recovery can finish this without replay.
  void expectRun(String pid, String source, String? turn) {
    final state = chatState(chatId!);
    if (creationPending(chatId!) ||
        state['draftTarget'] != pid ||
        state['draft'] != source ||
        state['turn'] != turn) {
      throw expired;
    }
  }

  void trackRun(String attempt, String pid, String sql, {Json? layoutChange}) {
    final owner = chatId!;
    final state = chatState(owner);
    if (state['draft'] != sql || state['draftTarget'] != pid) return;
    prefer(
      'sql:$attempt',
      jsonEncode({
        'owner': owner,
        'text': digest(sql),
        'turn': state['turn'],
        'layoutChange': ?layoutChange,
      }),
    );
  }

  void clearRun(String? owner, String pid, String sql, String attempt) {
    if (owner == null) return;
    final state = chatState(owner);
    if (state['draftTarget'] != pid ||
        state['draft'] != sql ||
        state['delivery'] != null) {
      return;
    }
    state.addAll({'draft': '', 'start': 0, 'end': 0, 'turn': attempt});
    cat.execute('UPDATE chat SET state=?,has_draft=? WHERE id=?', [
      jsonEncode(state),
      meaningful(state) ? 1 : 0,
      owner,
    ]);
  }

  void checkDelivery(String pid, Statement plan, {bool direct = false}) {
    if (plan.design == null) return;
    final Json seal = jsonDecode(plan.design!);
    final state = chatState(chatId!);
    if (digest(state['canvases']?[pid]) != digest(seal['draft'])) throw expired;
    if (state['sessions']?[pid] != null &&
        seal['next'] != null &&
        seal['step'] != null) {
      rebaseSession(
        duplicate(state['sessions'][pid]),
        seal['draft'],
        seal['next'],
        seal['step'],
      );
    }
    if (direct) return;
    final session = state['sessions']?[pid];
    if (session?['editing'] != null &&
        (seal['subject'] == null || seal['subject'] == session?['table'])) {
      throw const Problem(
        'Finish or cancel the newer edit in Design before using this SQL.',
      );
    }
    if (seal['definition'] == true || plan.link != null) {
      throw const Problem('Save protected table changes in Design.');
    }
    if (state['draftTarget'] != pid ||
        state['draft'] != plan.source ||
        state['delivery'] != digest(plan.design) ||
        digest(state['canvases']?[pid]) != digest(seal['draft'])) {
      throw expired;
    }
  }

  /// Called inside the catalog transaction that publishes the receipt.
  /// Rollback leaves the exact composer and visual draft in place.
  void _moveLayout(String pid, String from, String? to) {
    final row = cat.select('SELECT state FROM project WHERE id=?', [
      pid,
    ]).firstOrNull;
    if (row == null) return;
    final Json layout = jsonDecode(row['state']);
    bool matches(String key) => sqliteDesignKey(key) == sqliteDesignKey(from);
    for (final section in ['positions', 'sheetScroll', 'pages']) {
      final Json? index = layout[section];
      if (index == null) continue;
      final key = index.keys.where(matches).firstOrNull;
      if (key == null) continue;
      final value = index.remove(key);
      if (to != null) index[to] = value;
    }
    if (layout['focused'] is String && matches(layout['focused'])) {
      layout['focused'] = to;
    }
    cat.execute('UPDATE project SET state=? WHERE id=?', [
      jsonEncode(layout),
      pid,
    ]);
  }

  void settleDesign(String id, String pid, bool committed) {
    final runKey = 'sql:$id';
    final run = preference(runKey);
    if (run != null) {
      if (committed) {
        final Json ref = jsonDecode(run);
        final Json? move = ref['layoutChange'];
        if (move != null) _moveLayout(pid, move['from'], move['to']);
        final current = chatState(ref['owner']);
        if (current['turn'] == ref['turn'] &&
            digest(current['draft']) == ref['text']) {
          clearRun(ref['owner'], pid, current['draft'], id);
        }
      }
      cat.execute('DELETE FROM preference WHERE name=?', [runKey]);
    }
    final key = 'design:$id';
    final encoded = preference(key);
    if (encoded == null) return;
    if (committed) {
      final Json payload = jsonDecode(encoded);
      final Json next = payload['next'], step = payload['step'];
      final String owner = next['chat'];
      final state = chatState(owner);
      final direct = payload['direct'] == true;
      if (!direct && state['delivery'] != payload['delivery'] ||
          state['canvases']?[pid]?['token'] != payload['token']) {
        throw expired;
      }
      final Json canvases = state['canvases'];
      final Json? currentSession = state['sessions']?[pid];
      if (currentSession != null) {
        rebaseSession(currentSession, canvases[pid], next, step);
      }
      if ((next['ops'] as List).isEmpty) {
        canvases.remove(pid);
      } else {
        canvases[pid] = next;
      }
      if (!direct ||
          state['delivery'] == payload['delivery'] &&
              state['draft'] == payload['source'] &&
              state['draftTarget'] == pid) {
        state.remove('delivery');
        state.remove('deliveryScope');
        state.addAll({'draft': '', 'start': 0, 'end': 0});
      }
      final Json? session = state['sessions']?[pid];
      final subject = step['kind'] == 'create' ? step['id'] : step['table'];
      session?['undo']?.remove(subject);
      if (session != null && session['origin'] != null) {
        session['origin'] = {...next}..remove('ops');
      }
      final returnToChat =
          direct &&
          step['kind'] == 'create' &&
          session?['fromComposer'] == true;
      if (session != null &&
          session['table'] ==
              (step['kind'] == 'create' ? step['id'] : step['table'])) {
        final kind = step['kind'];
        if (kind == 'create') {
          session.remove('table');
          session.remove('fromComposer');
        }
        if (kind == 'drop') session.remove('table');
        if (kind == 'rename' && step['field'] == null) {
          session['table'] = step['name'];
        }
      }
      if (direct &&
          session != null &&
          session['editing'] == null &&
          (session['table'] == subject ||
              step['kind'] == 'rename' &&
                  step['field'] == null &&
                  session['table'] == step['name'])) {
        session.remove('table');
        session.remove('columns');
      }
      state.addAll({'turn': id, 'design': direct && !returnToChat});
      cat.execute('UPDATE chat SET state=?,has_draft=? WHERE id=?', [
        jsonEncode(state),
        meaningful(state) ? 1 : 0,
        owner,
      ]);
      final kind = step['kind'];
      if (kind == 'create') {
        _moveLayout(pid, step['id'], step['table']);
      } else if (kind == 'drop') {
        _moveLayout(pid, step['table'], null);
      } else if (kind == 'rename' && step['field'] == null) {
        _moveLayout(pid, step['table'], step['name']);
      }
    }
    cat.execute('DELETE FROM preference WHERE name=?', [key]);
  }
}
