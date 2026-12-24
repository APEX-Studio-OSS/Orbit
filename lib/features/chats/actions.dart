part of '../../app/workspace.dart';

extension _ChatActions on _WorkspaceState {
  Future<Json> chatScope(String id) async {
    final owner = chat, origin = generation, stamp = epoch;
    if (!await prepareSwitch() ||
        !mounted ||
        owner != chat ||
        !foreground ||
        stamp != epoch ||
        origin != generation) {
      throw const Problem('Finish saving your work before editing a chat.');
    }
    final Json info = await ask('chatScope', {'id': id});
    if (!mounted ||
        !foreground ||
        owner != chat ||
        origin != generation ||
        stamp != epoch) {
      throw staleChatScope;
    }
    return {
      ...info,
      'id': id,
      'owner': owner,
      'generation': origin,
      'epoch': stamp,
    };
  }

  Future<void> commitChatAction(Json scope, String? title) async {
    final String id = scope['id'];
    final deleting = title == null;
    if (!mounted ||
        !foreground ||
        busy ||
        applying ||
        editingChat ||
        loading ||
        switching ||
        changingMode ||
        epoch != scope['epoch'] ||
        generation != scope['generation'] ||
        chat != scope['owner'] ||
        saveFailed ||
        drafts.isNotEmpty ||
        debounce?.isActive == true) {
      throw staleChatScope;
    }
    // No asynchronous work between accepting the explicit action and taking
    // the repository lock. The worker checks the persisted snapshot again.
    editingChat = true;
    try {
      final result = await ask(deleting ? 'deleteChat' : 'renameChat', {
        'id': id,
        'stamp': scope['stamp'],
        if (deleting) 'retain': scope['retain'] != false,
        if (!deleting) 'title': title,
      });
      if (!mounted) return;
      if (!deleting) {
        if (id == chat) {
          state.addAll({'customTitle': result, 'titleEdited': true});
        }
        return;
      }
      final Json designs = result;
      final current = designs[pid];
      drafts.remove(id);
      for (final key
          in designHistories.keys.where((k) => k.startsWith('$id/')).toList()) {
        final history = designHistories.remove(key)!;
        final parts = key.split('/');
        final String? replacement = designs[parts[1]]?['id'];
        if (replacement != null) {
          history.detach(replacement);
          designHistories['$replacement${key.substring(id.length)}'] = history;
        }
      }
      redraw(() {
        retained.removeWhere((item) => item['id'] == id);
        if (current != null) retained = [Json.from(current), ...retained];
        if (id != chat) return;
        debounce?.cancel();
        epoch++;
        generation++;
        historyRequest++;
        canvasSession++;
        canvasKey = GlobalKey<DesignerState>();
        chat = uid();
        paging = false;
        history = [];

        // Keep only the database's map and sheet layout. Do not reload,
        // activate, or run recovery on any practice database during deletion.
        state = {
          for (final k in [
            'positions',
            'focused',
            'view',
            'sheetScroll',
            'pages',
          ])
            if (state.containsKey(k)) k: state[k],
        };
        modeRequest++;
        canvasMounted = focusedDesign = changingMode = false;
        modeClock.value = 0;
        editor.clear();
        focus.unfocus();
      });
    } finally {
      editingChat = false;
      if (mounted && tileWaiting) scheduleMicrotask(handleTile);
    }
  }
}
