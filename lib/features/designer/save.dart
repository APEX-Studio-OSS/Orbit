part of 'design.dart';

extension _TableSave on DesignerState {
  VoidCallback? get undoDraft =>
      !saving &&
          !stale &&
          !checkingKey &&
          sessionState.phase != EditPhase.outcomeUnknown &&
          (canRestoreEditor ||
              track.canUndo ||
              editingName != null ||
              _columnPast.isNotEmpty)
      ? () => travel(false)
      : null;

  Widget dock() {
    final create = creation(selected) != null;
    final changed = hasFieldChange || staged.any((c) => ownerOf(c) == selected);
    if (sessionState.phase == EditPhase.outcomeUnknown) {
      return TableDock(
        label: 'Check Result',
        commit: widget.reload,
        editTools: const Text('Save Unconfirmed'),
      );
    }
    if (stale) {
      return TableDock(
        label: 'View Drafts',
        commit: () => _show(_View.recovery),
        editTools: const Text('Table changed. Read only.'),
      );
    }
    final enabled = !checkingKey && !saving && (changed || create);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TableDock(
          historyStep: historyStep,
          undo: undoDraft,
          redo:
              !saving &&
                  !checkingKey &&
                  (restoredEditor ||
                      _columnFuture.isNotEmpty ||
                      (_columnPast.isEmpty &&
                          track.canRedo &&
                          editingName == null))
              ? () => travel(true)
              : null,
          label: saving && widget.writing
              ? 'Saving…'
              : create
              ? 'Create Table'
              : 'Save',
          commit: enabled ? submitTable : null,
        ),
      ],
    );
  }

  void focusProblem() {
    final conflict = sessionState.conflict;
    if (conflict?.action == RecoveryAction.undoDelete) {
      final operation = current
          .where(
            (o) => o['kind'] == 'delete' && o['rid'] == conflict!.selection.row,
          )
          .firstOrNull;
      if (operation != null) {
        ops.remove(operation);
        capture();
      }
      return;
    }
    if (renaming ||
        creation(selected) != null &&
            tableIssue(creation(selected)!['table']) != null) {
      showAnchor(('title', selected), focus: _titleFocus);
      return;
    }
    if (columnActive || creation(selected) != null) {
      if (columnFolded) repaint(() => columnFolded = false);
      section(true);
      final names = <String>{};
      final f =
          workingColumn ??
          projected
              .where(
                (v) =>
                    nameIssue(v['name']) != null ||
                    !names.add(sqliteDesignKey(v['name'].trim())) ||
                    !compatible(v),
              )
              .firstOrNull;
      if (f != null) showAnchor(f['id'], focus: focusFor(f['id']));
      return;
    }
    section(false);
    final t = editableTable(live(selected)!);
    final rows = rowsOf(t);
    for (final (i, r) in rows.indexed) {
      final target = editing?['rid'] ?? conflict?.selection.row;
      if (target != null && target != r['rid']) continue;
      final field = editing?['col'] ?? conflict?.selection.field;
      final j = t.fields.indexWhere(
        (f) => field != null
            ? f.name == field
            : r['insert'] != null &&
                  !f.generated &&
                  !f.autoKey &&
                  (f.key || f.required && !f.hasDefault) &&
                  r['insert']['patch'][f.name] == null,
      );
      if (j < 0 || lockReason(r, t.fields[j]) != null) continue;
      activateCell(t, r, i, j);
      showAnchor((
        r['rid'],
        t.fields[j].name,
        i,
      ), focus: t.fields[j].parent == null ? node : null);
      return;
    }
  }

  /// Serialize the removal behind prior autosaves. A failure republishes the
  /// original values and history, including the last incomplete field.
  Future<void> discardGroup(
    String id, {
    Json? unfinished,
    Json? builder,
  }) async {
    if (saving) return;
    finish();
    timer?.cancel();
    publish();
    final origin = (
      widget.chat,
      widget.pid,
      widget.session,
      generation,
      digest([base, ops, detached, undo, blank]),
    );
    final label = unfinished != null
        ? 'unfinished value'
        : 'pending edits and undo history';
    final returnToSql = builder != null && fromComposer;
    if ((builder == null || !blankTable(builder) || undo.containsKey(id)) &&
        !await widget.confirm(
          builder != null ? 'Discard This Table Draft?' : 'Discard $label?',
          builder != null
              ? 'Remove the unfinished definition of ${title(id)} from ${widget.name}? Stored tables will stay as they are.'
              : 'Remove only the $label from this chat? Stored data will stay.',
          builder != null ? 'Discard Draft' : 'Discard',
        )) {
      return;
    }
    if (!mounted ||
        saving ||
        origin !=
            (
              widget.chat,
              widget.pid,
              widget.session,
              generation,
              digest([base, ops, detached, undo, blank]),
            )) {
      return;
    }
    final beforeEdit = editing;
    final beforeOps = List<Json>.of(ops),
        beforeDetached = List<Json>.of(detached);
    final prior = (
      base,
      blank,
      selected,
      _view,
      fromComposer,
      undo[id],
      positions[id],
      scroll[id],
      pages[id],
    );
    timer?.cancel();
    saving = true;
    if (unfinished != null) {
      detached.remove(unfinished);
    } else {
      ops.removeWhere((o) => ownerOf(o) == id);
      undo.remove(id);
      if (blank?['id'] == id) blank = null;
      if (live(id) == null) {
        positions.remove(id);
        scroll.remove(id);
        pages.remove(id);
      }
      if (selected == id) {
        editing = null;
        selected = null;
        fromComposer = false;
        _view = _View.recovery;
      }
    }
    base = {...base, 'token': uid()};
    if (ops.isEmpty && undo.isEmpty && blank == null) base = fresh();
    publish();
    repaint();
    bool saved = false;
    try {
      saved = await widget.flush();
    } catch (_) {
      saved = false;
    }
    if (!mounted) return;
    saving = false;
    if (!saved) {
      editing = beforeEdit;
      ops = beforeOps;
      detached
        ..clear()
        ..addAll(beforeDetached);
      base = prior.$1;
      blank = prior.$2;
      selected = prior.$3;
      _view = prior.$4;
      fromComposer = prior.$5;
      if (prior.$6 != null) undo[id] = prior.$6;
      if (prior.$7 != null) positions[id] = prior.$7;
      if (prior.$8 != null) scroll[id] = prior.$8!;
      if (prior.$9 != null) pages[id] = prior.$9!;
      publish();
      message('Could not save the discard. Your draft is still here.');
      return;
    }
    if (unfinished == null) widget.forget?.call(id);
    if (selected == null) bindHistory();
    if (returnToSql || recoveryIds.isEmpty && detached.isEmpty) {
      _show(_View.map);
      if (returnToSql) widget.returnToSql();
    } else {
      invalidate();
      repaint();
    }
  }

  Future<void> submitTable() async {
    if (saving || _view != _View.table) return;
    repaint(() {
      deletionIssue = null;
      submitted = true;
    });
    if (!settle()) {
      focusProblem();
      return;
    }
    finish();
    final id = selected!, op = creation(id);
    FocusManager.instance.primaryFocus?.unfocus();
    final issue = op != null
        ? builderIssue(op)
        : rowIssue(editableTable(live(id)!));
    if (issue != null) {
      final missing =
          op == null &&
          rowsOf(editableTable(live(id)!)).any(
            (r) => editableTable(
              live(id)!,
            ).fields.any((f) => cellIssue(r, f) != null),
          );
      if (op != null &&
          (widget.tables.length >= 32 ||
              columnsOf(op).length > 32 ||
              columnsOf(op).where((f) => f['primary'] == true).length > 1)) {
        message(issue);
        showAnchor(('feedback', id));
        return;
      }
      if (!missing && op == null) {
        message(issue);
        showAnchor(('feedback', id));
        return;
      }
      focusProblem();
      return;
    }
    if (stale) {
      message('This table changed. Copy your pending values in View drafts.');
      return;
    }
    publish();
    final frozen = draft;
    if (frozen == null) return;
    final request = sessionState.begin(EditCommand.save);
    if (request == null) return;
    final tag = track.ticket, owner = generation;
    bool current() =>
        mounted &&
        owner == generation &&
        selected == id &&
        track.current(tag) &&
        sessionState.current(request);
    repaint(() {
      saving = true;
      error = null;
    });
    try {
      if (!sessionState.committing(request)) return;
      final receipt = await widget.commit(duplicate(frozen), id, request.id);
      if (current() && receipt != null) {
        sessionState.finish(request, EditPhase.saved, attempt: receipt);
      } else if (current() && widget.unsaved) {
        sessionState.finish(request, EditPhase.storageFailure);
      }
    } catch (e) {
      if (current()) {
        if (e is EditUncertain && e.request == request.id) {
          sessionState.finish(request, EditPhase.outcomeUnknown);
        }
        if (e is EditRejected) {
          rejection = e;
          sessionState.conflict = e.conflict;
          repaint();
          later(() {
            if (mounted && rejection == e && !saving) revealRejection();
          });
          return;
        }
        if (e is Problem && e.code == 13) {
          sessionState.finish(request, EditPhase.storageFailure);
        }
        showAnchor(('feedback', id));
        message(
          e is Problem
              ? e.message
              : 'Could not finish this change. The draft is still here.',
        );
      }
    } finally {
      if (current()) sessionState.finish(request, EditPhase.editing);
      if (mounted) repaint(() => saving = false);
    }
  }
}
