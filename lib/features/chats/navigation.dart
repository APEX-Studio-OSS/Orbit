part of '../../app/workspace.dart';

extension _Navigation on _WorkspaceState {
  Future<void> newChat() async {
    if (!foreground ||
        busy ||
        applying ||
        loading ||
        switching ||
        editingChat ||
        selectingDatabase ||
        changingMode) {
      return;
    }
    final destination = uid(), source = pid;
    await load(null, false, destination);
    if (mounted &&
        chat == destination &&
        pid == source &&
        !design &&
        available &&
        editor.text.isEmpty &&
        loadError == null) {
      requestTileKeyboard();
    }
  }

  Future<void> handleTile() async {
    if (!tileWaiting ||
        !foreground ||
        identitySaving ||
        !mounted ||
        loading ||
        busy ||
        switching ||
        applying ||
        editingChat ||
        changingMode ||
        selectingDatabase ||
        saveFailed ||
        loadError != null) {
      return;
    }
    final pending = activeOrbitSheet(context);
    if (pending != null) {
      await pending;
      if (mounted && tileWaiting) scheduleMicrotask(handleTile);
      return;
    }
    tileWaiting = false;
    Navigator.of(context).popUntil((route) => route.isFirst);
    scaffold.currentState?.closeDrawer();
    await newChat();
    if (mounted) {
      await WidgetsBinding.instance.endOfFrame;
      try {
        await documents.invokeMethod<void>('tileReady');
      } on MissingPluginException {
        // Test binding has no Android view.
      }
    }
  }

  Widget sidebar({bool pinned = false}) => Drawer(
    width: pinned ? 272 : math.min(380, MediaQuery.sizeOf(context).width * .84),
    elevation: 0,
    shadowColor: const Color(0x44091826),
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadiusDirectional.horizontal(
        end: Radius.circular(26),
      ),
      side: BorderSide(color: line(context)),
    ),
    child: ChatDrawer(
      key: ValueKey((chat, generation)),
      current: chat,
      toolsKey: drawerTools,
      name: prefs['name'] ?? '',
      avatar: avatar(26),
      changes: historyChanges,
      resume: openDraft,
      // Retained work has no chat row until opened. Merge it only into the
      // presentation so search, pagination and chat ownership stay intact.
      kept: [
        for (final item in retained)
          if (available && item['target'] == null)
            <String, dynamic>{
              'id': item['id'],
              'modified': item['date'] ?? 0,
              'title': item['table'] ?? 'Table Draft',
              'database': name,
              'owner': pid,
              'draft': true,
              'kept': true,
            },
      ],
      prepare: () async {
        final token = generation;
        return await flush() && token == generation && !editingChat;
      },
      cancelSearch: widget.repo.cancelSearch,
      find: (term, offset) async {
        final stamp = generation;
        final page = entriesOf(
          await ask('recent', {
            'query': term,
            'offset': offset,
            if (offset != 0 && cursorTerm == term && cursorOffset == offset)
              'after': chatCursor,
          }),
        );
        if (mounted && stamp == generation && page.isNotEmpty) {
          cursorTerm = term;
          cursorOffset = offset + page.length;
          chatCursor = {
            'modified': page.last['modified'],
            'seq': page.last['seq'],
          };
        }
        return page;
      },
      scope: chatScope,
      commit: commitChatAction,
      onChat: (id) {
        if (editingChat) return;
        scaffold.currentState?.closeDrawer();
        if (id != chat) load(null, false, id, true);
      },
      manage: () => nav(browseDatabases),
      settings: () => nav(settings),
    ),
  );

  Future<void> recoverKept(Json row) async {
    final token = generation;
    final String id = row['id'];
    bool current() =>
        mounted &&
        available &&
        generation == token &&
        pid == row['owner'] &&
        !busy &&
        !switching &&
        !changingMode;
    if (!current() ||
        !await prepareSwitch() ||
        !current() ||
        editingChat ||
        !retained.any((e) => e['id'] == id && e['target'] == null)) {
      return;
    }
    editingChat = true;
    try {
      await ask('resumeDesign', {'id': id});
      if (!current()) return;
      redraw(() => retained.removeWhere((e) => e['id'] == id));
    } finally {
      editingChat = false;
    }
    if (!current()) return;
    await load(null, true, id, true);
    if (mounted && chat == id && available && pid == row['owner']) {
      await openDraft({'id': id});
    }
  }

  Future<void> openDraft(Json row) async {
    if (busy || switching || editingChat || changingMode || selectingDatabase) {
      return;
    }
    scaffold.currentState?.closeDrawer();
    if (row['kept'] == true) {
      await safe(() => recoverKept(row));
      return;
    }
    final String id = row['id'];
    if (chat != id) await load(null, false, id, true);
    if (!mounted || chat != id || !available || busy || switching) return;
    final owners = <String>{
      ...Json.from(state['canvases'] ?? {}).keys,
      for (final e in Json.from(state['sessions'] ?? {}).entries)
        if (e.value['editing'] != null ||
            e.value['detached'] != null ||
            e.value['blank'] != null ||
            (e.value['undo'] as Map?)?.isNotEmpty == true)
          e.key,
    };
    if (owners.isEmpty) return;
    final origin = generation;
    final sql =
        editor.text.isNotEmpty ||
        (state['parkedSql'] as Map?)?.isNotEmpty == true;
    String? target = owners.first;
    if (sql || owners.length > 1) {
      target = await sheet<String>(
        'Choose Draft',
        (_) => stack([
          if (sql)
            option(
              OrbitGlyph.code,
              'SQL Draft',
              () => Navigator.pop(context, ''),
            ),
          for (final owner in owners)
            option(
              OrbitGlyph.table,
              'Design · ${owner == pid ? name : projects.where((p) => p["id"] == owner).firstOrNull?["name"] ?? "Unavailable Database"}',
              () => Navigator.pop(context, owner),
            ),
        ]),
      );
    }
    if (!mounted || target == null || generation != origin || chat != id) {
      return;
    }
    if (target.isEmpty) {
      await mode(false);
      return;
    }
    if (pid != target) await chooseDatabase(target, null);
    if (!mounted || pid != target || chat != id || !available) return;
    final session = state['sessions']?[pid];
    final ops = entriesOf(state['canvases']?[pid]?['ops']);
    final held = session?['detached'];
    String? table = session?['table'] ?? session?['blank']?['id'];
    if (table == null && ops.isNotEmpty) {
      table = ownerOf(ops.first);
    }
    if (table == null && held is List) {
      table = held.firstOrNull?['table'];
    }
    await mode(true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && design && pid == target && chat == id) {
      if (held is List && held.isNotEmpty && held.first['resume'] != true) {
        canvasKey.currentState?.recoverDetached();
        return;
      }
      canvasKey.currentState?.resumeTable(table);
    }
  }
}
