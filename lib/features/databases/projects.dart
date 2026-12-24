part of '../../app/workspace.dart';

extension _Projects on _WorkspaceState {
  void nav(VoidCallback go) {
    scaffold.currentState?.closeDrawer();
    go();
  }

  Future<List<Json>> directory({bool includeTables = true}) async {
    if (!includeTables) {
      return entriesOf(await ask('directory', {'includeTables': false}));
    }
    final request = ++directoryRequest;
    final items = entriesOf(await ask('directory', {'cache': directoryCache}));
    if (mounted && request == directoryRequest) {
      directoryCache = {for (final item in items) item['id']: item};
    }
    return items;
  }

  void browseDatabases() => databases(null, true);
  void databasePage() => databases();
  void pickDatabase() {
    if ((!design || !focusedDesign) && !changingMode && !selectingDatabase) {
      databases();
    }
  }

  void databases([VoidCallback? after, bool browse = false]) => safe(() async {
    final key = chat, origin = generation, target = pid;
    bool current() =>
        mounted &&
        key == chat &&
        origin == generation &&
        target == pid &&
        !switching;
    if (!await prepareSwitch() || !current()) return;
    final unavailableCopies = await ask('hasUnavailableCopies') == true;
    if (!current()) return;
    final result = await uniquePage<String>(
      'Databases',
      (_) => DatabasePage(
        recover: unavailableCopies
            ? () => Navigator.pop(context, "#copies")
            : null,
        active: !browse && available ? pid : null,
        select: browse ? null : (id) => Navigator.pop(context, id),
        initial: projects,
        fetch: directory,
        create: () async {
          final created = await databaseForm();
          if (created == null || !mounted || !current()) return;
          if (!browse) {
            Navigator.pop(context, created);
            return;
          }
          // The worker creates without selecting. A reserved first workspace
          // materializes under its existing ID, including its chat and drafts.
          if (project['proposed'] == true && created == pid) {
            await load(null, false, key);
          } else {
            final refreshed = entriesOf(await ask('projectList'));
            if (current()) redraw(() => projects = refreshed);
          }
        },
        manage: manage,
      ),
    );
    if (!current() ||
        result == null ||
        busy ||
        !foreground ||
        !await prepareSwitch() ||
        !current()) {
      return;
    }
    if (result == "#copies") {
      await recoverCopies();
      return;
    }
    if (!browse) await chooseDatabase(result, after);
  });

  Future<void> chooseDatabase(String id, VoidCallback? after) async {
    if (!mounted ||
        !foreground ||
        busy ||
        switching ||
        applying ||
        editingChat ||
        selectingDatabase ||
        changingMode ||
        loading) {
      return;
    }
    if (id == pid && available && project['proposed'] != true) {
      after?.call();
      return;
    }
    final origin = generation, owner = chat, source = pid;
    redraw(() => selectingDatabase = true);
    try {
      if (!await prepareSwitch() ||
          !mounted ||
          !foreground ||
          generation != origin ||
          source != pid ||
          chat != owner ||
          busy ||
          applying ||
          switching ||
          changingMode) {
        return;
      }
      await load(id, true);
    } finally {
      if (mounted) redraw(() => selectingDatabase = false);
    }
    if (mounted && available && chat == owner && pid == id) after?.call();
  }

  void restoreCurrent() => safe(() async {
    final id = pid, label = name, owner = chat, origin = generation;
    if (project['archived'] != 1 ||
        !await prepareSwitch() ||
        !mounted ||
        owner != chat ||
        origin != generation) {
      return;
    }
    await widget.repo.call('manage', id, {
      'action': 'restore',
      'expected': label,
      'archived': 1,
    });
    if (mounted && owner == chat && origin == generation) await load(id);
  });

  Future<void> manage(Json item, BuildContext anchor) async {
    final archived = item['archived'] == 1;
    final stamp = epoch, owner = chat, origin = generation;
    final String label = item['name'], id = item['id'];
    final action = await orbitMenu<String>(
      anchor,
      [
        const OrbitChoice('rename', 'Rename', OrbitGlyph.edit),
        if (archived)
          const OrbitChoice('restore', 'Restore', OrbitGlyph.archive)
        else
          const OrbitChoice('archive', 'Archive', OrbitGlyph.archive),
        if (archived)
          const OrbitChoice(
            'delete',
            'Delete Permanently',
            OrbitGlyph.trash,
            danger: true,
          ),
      ],
      title: label,
      description: databaseSummary(context, item, withSize: true),
    );
    if (action == null ||
        !mounted ||
        !foreground ||
        chat != owner ||
        epoch != stamp ||
        generation != origin ||
        id != item['id']) {
      return;
    }
    if (action == 'rename') {
      if (await databaseForm(item) == null) return;
    } else {
      var chosen = action;
      Json? scope;
      if (action == 'delete') {
        if (!await prepareSwitch() || !mounted || origin != generation) return;
        scope = await widget.repo.call('copies', id);
        if (!mounted || origin != generation || !foreground) return;
        final copies = scope!;
        final choice = await showOrbitSheet<String>(
          context: context,
          builder: (c) => OrbitSheetFrame(
            title: 'Delete “\u2068$label\u2069” Permanently?',
            body: Text(
              'This removes all tables${copies["backup"] == true ? " and the recovery copy" : ""}. '
              'Activity totals stay. This can’t be undone.\n\n'
              '${copies["attempts"]} history entries · ${copies["drafts"]} drafts · '
              '${copies["kept"]} retained table drafts.\n'
              'Delete Permanently keeps these private copies read-only.',
            ),
            actions: [
              cancelAction(c, autofocus: true),
              redButton(
                'Delete Permanently',
                () => closeOrbitSheet(c, 'delete'),
              ),
              redButton(
                'Delete And Remove Private Copies',
                () => closeOrbitSheet(c, 'deleteAll'),
              ),
            ],
          ),
        );
        if (choice == null || !mounted || origin != generation || !foreground) {
          return;
        }
        chosen = choice;
      }
      if (!mounted ||
          epoch != stamp ||
          chat != owner ||
          !await prepareSwitch() ||
          !mounted ||
          epoch != stamp ||
          generation != origin ||
          chat != owner) {
        return;
      }
      final args = <String, dynamic>{
        'action': chosen,
        if (scope != null) 'name': scope['stamp'],
        'expected': label,
        'archived': item['archived'],
      };
      if (chosen == 'deleteAll') {
        await removeCopies('manage', id, args);
        return;
      }
      await widget.repo.call('manage', id, args);
    }
    // Updating the directory must never activate a database, including
    // on a restore. Only a deliberate selection calls switchTo.
    if (!mounted ||
        owner != chat ||
        editingChat ||
        switching ||
        generation != origin) {
      return;
    }
    directoryRequest++;
    directoryCache.remove(id);
    final updated = entriesOf(await ask('projectList'));
    if (!mounted ||
        owner != chat ||
        editingChat ||
        switching ||
        generation != origin) {
      return;
    }
    redraw(() {
      projects = updated;
      if (id != pid) return;
      epoch++;
      final match = updated.where((p) => p['id'] == id).firstOrNull;
      if (match != null) project = match;
      if (action == 'rename' && draftTarget == pid) state['draftName'] = name;
      if (action == 'rename') return;
      generation++;
      historyRequest++;
      paging = false;
      canvasSession++;
      canvasKey = GlobalKey<DesignerState>();
      tables = [];
      diagnostic = switch (action) {
        'restore' => 'Database restored. Select it to resume your work.',
        'archive' =>
          'This database is archived. Restore it from Databases or choose another.',
        _ => 'This database has been removed. Choose another to continue.',
      };
    });
  }

  void projectForm() => safe(() async {
    final created = await databaseForm();
    if (created != null && mounted) await chooseDatabase(created, null);
  });

  Future<String?> databaseForm([Json? p]) {
    final owner = chat, origin = generation, token = epoch;
    FocusManager.instance.primaryFocus?.unfocus();
    return showOrbitSheet<String>(
      context: context,
      guarded: true,
      builder: (_) => OrbitNameSheet(
        title: p == null ? 'New Database' : 'Rename Database',
        label: 'Database Name',
        initial: p?['name'] ?? '',
        submitLabel: p == null ? 'Create Database' : 'Save',
        commit: (c, next) async {
          bool current() =>
              mounted &&
              foreground &&
              c.mounted &&
              owner == chat &&
              token == epoch &&
              generation == origin &&
              ModalRoute.isCurrentOf(c) == true;
          if (!current() || !await prepareSwitch() || !current()) {
            throw const Problem('Reopen the database after saving your draft.');
          }
          if (p == null) return await ask('create', {'name': next}) as String;
          final String id = p['id'];
          await widget.repo.call('manage', id, {
            'action': 'rename',
            'name': next,
            'expected': p['name'],
            'archived': p['archived'],
          });
          return id;
        },
      ),
    );
  }
}
