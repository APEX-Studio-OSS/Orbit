part of 'design.dart';

extension _Feedback on DesignerState {
  void clearFeedback() {
    deletionIssue = null;
    error = checkedRow = checkedField = null;
    sessionState.conflict = null;
    rejection = null;
  }

  String? cellIssue(Json row, Field field) {
    final rid = row['rid'];
    final conflict = sessionState.conflict;
    if (conflict != null &&
        conflict.selection.row == rid &&
        conflict.selection.field == field.name) {
      return conflict.reason;
    }
    if (checkedRow == rid && checkedField == field.name && error != null) {
      return error;
    }
    if (!submitted ||
        row['insert'] == null ||
        field.generated ||
        field.autoKey) {
      return null;
    }
    final current =
        cellActive && editing!['rid'] == rid && editing!['col'] == field.name;
    if (current &&
        editing!['changed'] == true &&
        editing!['valueMode'] != 'omit' &&
        editing!['valueMode'] != 'null') {
      return null;
    }
    if ((field.key || field.required && !field.hasDefault) &&
        row['insert']['patch'][field.name] == null) {
      return '${fieldTitle(field)} is required.';
    }
    return null;
  }

  Widget issueLine(String? text) => OrbitExpansion(
    child: text == null
        ? const SizedBox(width: double.infinity)
        : Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(6, 5, 6, 4),
              child: Text(text, style: small.copyWith(color: danger)),
            ),
          ),
  );

  Widget sectionFeedback() {
    final conflict = sessionState.conflict;
    final undoDelete = conflict?.action == RecoveryAction.undoDelete;
    final local =
        conflict != null &&
        !undoDelete &&
        conflict.selection.row != null &&
        !columns &&
        rowsOf(
          editableTable(live(selected)!),
        ).any((row) => row['rid'] == conflict.selection.row);
    final editingTitle =
        renaming && tableIssue(_formName.text, original: selected) != null;
    final visible =
        local ||
            checkedRow != null && !columns ||
            columnActive && columns ||
            editingTitle
        ? null
        : conflict?.reason ?? error;
    return Column(
      key: anchor(('feedback', selected)),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        issueLine(deletionIssue ?? visible),
        if (undoDelete)
          TextButton(
            onPressed: focusProblem,
            child: const Text('Undo Deletion'),
          ).responsive()
        else if (visible != null &&
            conflict != null &&
            (conflict.selection.row != null ||
                conflict.selection.field != null))
          TextButton(
            onPressed: revealRejection,
            child: Text(
              conflict.selection.row == null ? 'Show Column' : 'Show Row',
            ),
          ).responsive(),
      ],
    );
  }

  Future<void> revealRejection() async {
    final failure = rejection;
    final conflict = failure?.conflict;
    if (conflict == null ||
        conflict.selection.table != selected ||
        conflict.action == RecoveryAction.undoDelete ||
        stale) {
      showAnchor(('feedback', selected));
      return;
    }
    final id = selected!, table = editableTable(live(id)!);
    final op = current.where((o) => o['id'] == failure!.operation).firstOrNull;
    if (op == null || failure!.revision != widget.revision) return;
    if (conflict.selection.row == null) {
      section(true);
      final field = fields(
        id,
      ).where((f) => f['id'] == conflict.selection.field).firstOrNull;
      if (field == null ||
          editing != null && workingColumn?['id'] != field['id']) {
        showAnchor(('feedback', id));
        return;
      }
      if (!columnActive) editColumn(field);
      repaint(() {
        sessionState.conflict = conflict;
        error = conflict.reason;
        columnFolded = false;
      });
      showAnchor(
        conflict.action == RecoveryAction.reviewRequired
            ? ('required', field['id'])
            : field['id'],
      );
      return;
    }
    if (columns) section(false);
    final int? position = op['position'];
    if (position != null && position > 0 && op['kind'] != 'insert') {
      final page = (position - 1) ~/ pageSize;
      if (page != (pages[id] ?? 0)) {
        pages[id] = page;
        data.remove(id);
        await loadRows(id);
      }
    }
    if (!mounted ||
        rejection != failure ||
        selected != id ||
        _view != _View.table) {
      return;
    }
    final rows = rowsOf(table);
    final i = rows.indexWhere((row) => row['rid'] == conflict.selection.row);
    if (i < 0) {
      showAnchor(('feedback', id));
      return;
    }
    final row = rows[i];
    repaint(() {
      inspectedIndex = i;
      activeRecord = row['rid'];
    });
    final j = table.fields.indexWhere(
      (f) => f.name == conflict.selection.field,
    );
    if (j < 0 || lockReason(row, table.fields[j]) != null) {
      showAnchor(('row', row['rid'], i));
    } else {
      activateCell(table, row, i, j);
      final field = table.fields[j];
      showAnchor((
        row['rid'],
        field.name,
        i,
      ), focus: field.parent == null ? node : null);
    }
  }

  void cancelTarget() {
    timer?.cancel();
    request++;
    keyCheck++;
    checkingKey = false;
    choices = null;
    linking = false;
    example = exampleError = null;
    revealing = null;
    submitted = false;
    clearFeedback();
  }

  void discardInsert(String id) {
    final op = current
        .where((v) => v['kind'] == 'insert' && v['id'] == id)
        .firstOrNull;
    if (saving || stale || op == null || activeRecord != id) return;
    final before = snapshot();
    final owned = cellActive && editing!['rid'] == id;
    final prior = owned && editing!['changed'] == true
        ? duplicate(editing!)
        : null;
    cancelTarget();
    if (owned) {
      editing = null;
      node.unfocus();
      input.clear();
    }
    ops.remove(op);
    activeRecord = null;
    final after = snapshot();
    restoredEditor = false;
    removedEditor = prior == null
        ? null
        : (
            table: selected!,
            edit: prior,
            after: after,
            staged: before != after,
          );
    capture();
  }

  void discardColumn(String id) {
    if (saving ||
        stale ||
        workingColumn?['id'] != id ||
        projected.length <= 1) {
      return;
    }
    final prior = duplicate(editing!);
    final before = snapshot();
    final column = workingColumn!;
    cancelTarget();
    focusFor(id).unfocus();
    if (prior['new'] == true) {
      editing = null;
      publish();
      repaint();
    } else if (column['source'] == null) {
      final remaining = fields(selected!)
        ..removeWhere((field) => field['id'] == id);
      if (remaining.isNotEmpty) stageFields(remaining);
    } else {
      acceptColumn(remove: true);
    }
    if (columnActive) return;
    restoredEditor = false;
    final after = snapshot();
    removedEditor = column['source'] == null
        ? (table: selected!, edit: prior, after: after, staged: before != after)
        : null;
  }

  bool get canRestoreEditor =>
      !restoredEditor &&
      removedEditor != null &&
      removedEditor!.table == selected &&
      editing == null &&
      snapshot() == removedEditor!.after;

  bool travelRemoval(bool redo) {
    final entry = removedEditor;
    if (entry == null || entry.table != selected) return false;
    if (redo &&
        restoredEditor &&
        editing != null &&
        jsonEncode(editing) == jsonEncode(entry.edit)) {
      if (cellActive) {
        discardInsert(editing!['rid']);
      } else if (columnActive) {
        discardColumn(workingColumn!['id']);
      }
      return true;
    }
    if (redo || !canRestoreEditor) return false;
    removedEditor = null;
    if (entry.staged && track.canUndo) travel(false);
    if (selected != entry.table) return true;
    final edit = duplicate(entry.edit);
    if (edit['mode'] == 'cell') {
      final rid = edit['rid'];
      if (!current.any((op) => op['id'] == rid)) {
        ops.add({
          'kind': 'insert',
          'table': selected,
          'id': rid,
          'patch': <String, dynamic>{},
        });
      }
      activeRecord = rid;
      input.value = editValue(edit['text'], caret: edit['caret']);
      columns = false;
    } else {
      columns = true;
      restoreName(edit);
    }
    editing = edit;
    removedEditor = entry;
    restoredEditor = true;
    if (columnActive) requestExample();
    publish();
    repaint();
    return true;
  }
}
