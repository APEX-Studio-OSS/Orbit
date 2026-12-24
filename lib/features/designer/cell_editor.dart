part of 'design.dart';

extension _CellEditor on DesignerState {
  String? lockReason(Json row, [Field? f]) {
    if (stale) {
      return 'The database changed. Open View drafts to recover your edits.';
    }
    if (deleting || overlay(row)?['kind'] == 'delete') {
      return 'Undo the deletion before editing.';
    }
    if (row['reason'] != null) return row['reason'];
    if (row['insert'] == null && (row['key'] as Map?)?.isNotEmpty != true) {
      return 'A complete row key is needed.';
    }
    if (f == null) return null;
    if (f.generated) return 'SQLite calculates this value.';
    final String? blocked = row['blocked']?[f.name];
    if (blocked != null) return blocked;
    final stored = row['data'][f.name];
    if (stored != null && row['insert'] == null) {
      try {
        final parsed = typedInput(f.type, stored.toString(), original: stored);
        if (parsed.runtimeType != stored.runtimeType || parsed != stored) {
          return 'This stored value needs its original SQLite type. Use SQL to edit it.';
        }
      } on DesignIssue {
        return 'This value cannot be edited here without losing information.';
      }
    }
    if (f.compositeLink) {
      return 'Edit all parts of this relationship together in SQL.';
    }
    if (f.parent != null && linkedParent(f) == null) {
      return 'The link needs one matching unique key.';
    }
    return null;
  }

  String editorFor(Json row, Field field) {
    final active =
        editing?['rid'] == row['rid'] && editing?['col'] == field.name;
    return valueEditor(
      field.type,
      original: row['data'][field.name],
      storage: active
          ? editing!['storage']
          : overlay(row)?['storage']?[field.name],
    );
  }

  void inspect(String reason, {String? label, String? exact}) {
    if (exact == null) {
      message('Read only · $reason');
      if (cellActive && editing?['picker'] != true) {
        final active = editing;
        later(() {
          if (identical(active, editing)) node.requestFocus();
        });
      }
      return;
    }
    showOrbitSheet<void>(
      context: context,
      builder: (c) => OrbitSheetFrame(
        title: 'Cell Value',
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Read only · $reason'),
            SelectableText(label ?? exact),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => closeOrbitSheet(c),
            child: const Text('Close'),
          ).responsive(),
          CopyControl(exact, label: 'Copy Value'),
        ],
      ),
    );
  }

  (int, int)? nextCell(Relation t, int row, int column, int direction) {
    final rows = rowsOf(t), count = t.fields.length;
    for (
      var k = row * count + column + direction;
      k >= 0 && k < rows.length * count;
      k += direction
    ) {
      final record = rows[k ~/ count], field = t.fields[k % count];
      if (lockReason(record, field) != null ||
          record['insert'] != null && field.autoKey) {
        continue;
      }
      return (k ~/ count, k % count);
    }
    return null;
  }

  void activateCell(Relation t, Json row, int i, int j, {int? caret}) {
    if (j < 0 || j >= t.fields.length) return;
    if (editing != null && !cellActive) {
      // Rebuild once the column transaction has settled. Its field IDs and
      // types may differ from the record the user originally touched.
      if (settle()) {
        message('Columns updated. Select a field to continue.');
      } else {
        section(true);
      }
      return;
    }
    final f = t.fields[j];
    final reason = lockReason(row, f);
    if (reason != null) {
      inspect(
        reason,
        label: display(row['data'][f.name]),
        exact: row['data'][f.name]?.toString(),
      );
      return;
    }
    if (cellActive) {
      if (editing!['rid'] == row['rid'] && editing!['col'] == f.name) return;
      final all = rowsOf(t);
      final previous = all.indexWhere((r) => r['rid'] == editing!['rid']);
      if (previous < 0 || editing!['picker'] == true) {
        message('Finish or cancel the current edit first.');
        return;
      }
      if (!finishCell(
        t,
        all[previous],
        previous,
        t.getField(editing!['col']),
        keepEmpty: editing!['rid'] == row['rid'],
      )) {
        return;
      }
    }
    activeRecord = row['rid'];
    final op = overlay(row);
    final patch = op?['patch'] as Map?;
    final old = patch?.containsKey(f.name) == true
        ? patch![f.name]
        : row['data'][f.name];
    final value = old?.toString() ?? '';
    input.value = editValue(value, caret: caret);
    editing = {
      'mode': 'cell',
      if (sqliteAffinity(f.type) == 'BLOB')
        'storage':
            op?['storage']?[f.name] ?? scalarStorage(row['data'][f.name]),
      'rid': row['rid'],
      'col': f.name,
      'text': value,
      'changed': false,
      if (old == null &&
          (row['insert'] == null || patch?.containsKey(f.name) == true))
        'valueMode': 'null',
      if (old == '') 'valueMode': 'empty',
      'picker': f.parent != null,
      'insert': row['insert'] != null,
      'page': pages[t.name],
      'schema': widget.schema,
      'revision': widget.revision,
    };
    error = null;
    choices = null;
    choicePage = 0;
    if (f.parent != null) {
      node.unfocus();
      loadChoices(f, 0);
    }
    publish();
    repaint();
    later(() {
      if (!cellActive ||
          editing!['rid'] != row['rid'] ||
          editing!['col'] != f.name) {
        return;
      }
      showAnchor((row['rid'], f.name, i));
      if (f.parent == null) node.requestFocus();
    });
  }

  bool finishCell(
    Relation t,
    Json row,
    int i,
    Field f, {
    int move = 0,
    bool keepEmpty = false,
  }) {
    final edit = editing;
    if (edit == null ||
        edit['rid'] != row['rid'] ||
        edit['col'] != f.name ||
        !cellActive) {
      return false;
    }
    if (input.value.composing.isValid && !input.value.composing.isCollapsed) {
      message('Finish composing this value first.');
      return false;
    }
    if (lockReason(row, f) != null ||
        edit['schema'] != widget.schema ||
        edit['revision'] != widget.revision ||
        row['reason'] != null) {
      message(
        'This row may have changed. Copy the value and reopen the latest row before editing.',
      );
      return false;
    }
    final next = move == 0 ? null : nextCell(t, i, t.fields.indexOf(f), move);
    if (move < 0 && next == null) return false;
    final insert = row['insert'] != null;
    final omit = edit['valueMode'] == 'omit';
    final clear = edit['valueMode'] == 'null';
    final empty = edit['valueMode'] == 'empty';
    final String? picked = edit['picked'];
    if (omit &&
        (!insert || !(f.autoKey || !f.key && (f.hasDefault || !f.required)))) {
      message('This field requires a value.');
      return false;
    }
    final currentOp = overlay(row);
    final explicit = edit['changed'] == true;
    // Do not mutate the last supplied value until the user can leave safely.
    if (insert &&
        (omit || !explicit && currentOp?['intent'] == true) &&
        !keepEmpty &&
        (next == null || next.$1 != i) &&
        !(currentOp!['patch'] as Map).keys.any((k) => k != f.name)) {
      final target =
          t.fields
              .where(
                (other) => !other.autoKey && lockReason(row, other) == null,
              )
              .firstOrNull ??
          f;
      message(
        'Enter at least one value to add this row. Try ${fieldTitle(target)}.',
      );
      return false;
    }
    if (!explicit &&
        insert &&
        !f.autoKey &&
        (f.key || f.required && !f.hasDefault) &&
        currentOp?['patch']?[f.name] == null) {
      message('${fieldTitle(f)} is required.');
      if (edit['picker'] != true) node.requestFocus();
      return false;
    }
    if (explicit) {
      if (currentOp == null && current.length >= draftLimit) {
        message('Save up to 64 changes together.');
        return false;
      }
      final String? text = clear
          ? null
          : empty
          ? ''
          : picked ?? input.text;
      if (!omit &&
          text == null &&
          (f.required || f.autoKey || insert && f.key)) {
        message('${fieldTitle(f)} is required.');
        return false;
      }
      final cell = CellValue.edit(
        f,
        insert: insert,
        changed: true,
        omit: omit,
        raw: text,
        original: row['data'][f.name],
        storage: edit['storage'],
      );
      if (cell.issue != null) {
        message(cell.issue!);
        if (edit['picker'] != true) node.requestFocus();
        return false;
      }
      final typed = cell.value;
      final original = row['data'][f.name];
      final same =
          omit ||
          !insert &&
              original == typed &&
              original.runtimeType == typed.runtimeType;
      final Json op =
          currentOp ??
          {
            'kind': 'update',
            'table': t.name,
            'id': uid(),
            'rid': row['rid'],
            'key': row['key'],
            'patch': <String, dynamic>{},
          };
      op['position'] = number(t, i);
      final Json patch = op['patch'];
      if (same) {
        patch.remove(f.name);
      } else {
        patch[f.name] = text;
      }
      if (same || text == null) {
        op['storage']?.remove(f.name);
      } else if (sqliteAffinity(f.type) == 'BLOB') {
        final Json classes = op['storage'] ??= <String, dynamic>{};
        classes[f.name] = editorFor(row, f);
      }
      if (insert) {
        op.remove('defaults');
        if (patch.isEmpty && omit) {
          op['intent'] = true;
        } else {
          op.remove('intent');
        }
      }
      if (patch.isEmpty && !insert) {
        ops.remove(op);
      } else if (currentOp == null) {
        ops.add(op);
      }
    }
    editing = null;
    request++;
    choices = null;
    error = null;
    final all = rowsOf(t);
    final pendingEmpty =
        insert &&
        row['insert']['defaults'] != true &&
        (row['insert']['patch'] as Map).isEmpty;
    if (pendingEmpty &&
        row['insert']['intent'] != true &&
        !keepEmpty &&
        (next == null || next.$1 != i)) {
      ops.remove(row['insert']);
    }
    if (explicit || pendingEmpty && !ops.contains(row['insert'])) {
      capture();
    } else {
      publish();
      repaint();
    }
    if (next != null) {
      final destination = all[next.$1];
      final index = rowsOf(
        t,
      ).indexWhere((item) => item['rid'] == destination['rid']);
      if (index >= 0) activateCell(t, destination, index, next.$2);
    } else {
      node.unfocus();
    }
    return true;
  }

  Relation? linkedParent(Field f) => widget.tables
      .where(
        (t) =>
            f.parent != null &&
            sqliteDesignKey(t.name) == sqliteDesignKey(f.parent!) &&
            t.fields.any(
              (k) =>
                  k.unique &&
                  sameAffinity(k.type, f.type) &&
                  sqliteDesignKey(k.name) == sqliteDesignKey(f.reference!),
            ),
      )
      .firstOrNull;
  Future<void> loadChoices(Field f, int page) async {
    final target = linkedParent(f);
    if (target == null) {
      message('This key is no longer available.');
      return;
    }
    final token = ++request, initial = generation;
    choices = null;
    choicePage = page;
    error = null;
    repaint();
    try {
      final result = await widget.ask('parentPage', {
        ...identity,
        'table': target.name,
        'page': page,
      });
      if (mounted && token == request && initial == generation) {
        repaint(() => choices = entriesOf(result));
      }
    } catch (e) {
      if (mounted && token == request && initial == generation) message('$e');
    }
  }

  Widget records(Relation t, Json row, int i, Field f) {
    final parent = linkedParent(f);
    if (parent == null) {
      return note(
        'Reopen this link to check the current parent key.',
        bad: true,
      );
    }
    final key = parent.fields
        .firstWhere(
          (k) => sqliteDesignKey(k.name) == sqliteDesignKey(f.reference!),
        )
        .name;
    final text = parent.fields.where(
      (k) => k.name != key && sqliteAffinity(k.type) == 'TEXT',
    );
    final name =
        text
            .where(
              (k) =>
                  ['name', 'title', 'label'].contains(sqliteDesignKey(k.name)),
            )
            .firstOrNull ??
        text.firstOrNull;
    final values = choices;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: Text('Choose From ${parent.name}', style: strong)),
            if (parent.count > pageSize) ...[
              action(
                OrbitGlyph.back,
                'Previous Records',
                choicePage == 0 ? null : () => loadChoices(f, choicePage - 1),
              ),
              Text('${choicePage + 1}'),
              action(
                OrbitGlyph.forward,
                'More Records',
                (choicePage + 1) * pageSize >= parent.count
                    ? null
                    : () => loadChoices(f, choicePage + 1),
              ),
            ],
          ],
        ),
        if (values == null && error == null)
          const LinearProgressIndicator()
        else if (values == null)
          TextButton(
            onPressed: () => loadChoices(f, choicePage),
            child: const Text('Try Again'),
          ).responsive()
        else if (values.isEmpty)
          const Text('Add a record to the other table first.')
        else
          SizedBox(
            height: 154,
            child: ListView.builder(
              primary: false,
              itemCount: values.length,
              itemBuilder: (context, index) {
                final record = values[index];
                final value = record['data'][key];
                final title = name == null ? null : record['data'][name.name];
                bool valid = false;
                if (value != null &&
                    record['reason'] == null &&
                    record['blocked']?[key] == null) {
                  try {
                    final typed = typedInput(
                      f.type,
                      value.toString(),
                      original: value,
                    );
                    valid =
                        typed == value &&
                        typed.runtimeType == value.runtimeType;
                  } on DesignIssue {
                    valid = false;
                  }
                }
                return ListTile(
                  title: Text(title?.toString() ?? parent.name),
                  enabled: valid,
                  subtitle: Text(
                    '$key · ${literal(value)}${valid ? "" : " · unavailable"}',
                  ),
                  selected: editing?['picked'] == value?.toString(),
                  onTap: valid
                      ? () {
                          if (editing?['rid'] != row['rid'] ||
                              editing?['col'] != f.name) {
                            return;
                          }
                          editing!
                            ..remove('valueMode')
                            ..['storage'] = scalarStorage(value)
                            ..['picked'] = value.toString()
                            ..['changed'] = true;
                          clearFeedback();
                          publish();
                          repaint();
                        }
                      : null,
                ).responsive();
              },
            ),
          ),
      ],
    );
  }

  Widget cellBar(Relation t, Json row, int i, Field f) {
    final picker = editing!['picker'] == true;
    final insert = row['insert'] != null;
    final edit = editing;
    // Special values remain an intent until the active cell is staged. They are
    // persisted with the active cell, without touching its original patch.
    void special(String mode) {
      if (!identical(editing, edit) || edit == null) return;
      edit.remove('picked');
      edit.addAll({'valueMode': mode, 'text': '', 'changed': true});
      input.value = const TextEditingValue(
        selection: TextSelection.collapsed(offset: 0),
      );
      clearFeedback();
      publish();
      repaint();
    }

    final textEditor = editorFor(row, f) == 'TEXT';
    final actions = <String, VoidCallback>{
      if (insert &&
          supportsDefaults(t) &&
          (row['insert']['patch'] as Map).isEmpty &&
          edit?['changed'] != true)
        'Use Defaults For This Row': () {
          if (!identical(editing, edit) || stale) return;
          row['insert']['defaults'] = true;
          editing = null;
          request++;
          node.unfocus();
          capture();
        },
      if (textEditor && !picker) 'Empty Text': () => special('empty'),
      if (textEditor && !picker)
        'Insert Line Break': () {
          if (!input.selection.isValid || !input.value.composing.isCollapsed) {
            return;
          }
          final range = input.selection;
          final value = input.value.replaced(range, '\n');
          input.value = value.copyWith(
            selection: TextSelection.collapsed(offset: range.start + 1),
          );
          editing!
            ..remove('valueMode')
            ..['text'] = input.text
            ..['changed'] = true;
          clearFeedback();
          publish();
          repaint();
        },
      if (!f.required && !f.autoKey && !(insert && f.key))
        'Set NULL': () => special('null'),
      if (insert &&
          (!f.autoKey ||
              t.fields.any(
                (field) => field != f && lockReason(row, field) == null,
              )) &&
          (f.autoKey || !f.key && (f.hasDefault || !f.required)))
        (f.autoKey
            ? 'Use Auto ID'
            : f.hasDefault
            ? 'Use Default'
            : 'Leave Unset'): () =>
            special('omit'),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (picker) records(t, row, i, f),
        if (!picker && sqliteAffinity(f.type) == 'BLOB')
          Wrap(
            spacing: 6,
            children: [
              for (final kind in const ['TEXT', 'INTEGER', 'REAL'])
                ChoiceChip(
                  label: Text(typeGuide[kind]!.first),
                  selected: editorFor(row, f) == kind,
                  onSelected: (selected) {
                    if (!selected ||
                        edit == null ||
                        !identical(edit, editing)) {
                      return;
                    }
                    edit['storage'] = kind;
                    if (edit['valueMode'] == null && input.text.isNotEmpty) {
                      edit['changed'] = true;
                    }
                    clearFeedback();
                    defer();
                    repaint();
                  },
                ).responsive(),
            ],
          ),

        Wrap(
          spacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final item in actions.entries)
              if (item.key == 'Insert Line Break')
                action(OrbitGlyph.next, item.key, item.value)
              else
                soft(item.key, item.value),
          ],
        ),
        if (picker)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: soft('Cancel', cancelEditing),
          ),
      ],
    );
  }
}
