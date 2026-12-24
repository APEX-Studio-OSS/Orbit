part of 'design.dart';

extension _Grid on DesignerState {
  Future<void> loadRows(String name) async {
    if (data.containsKey(name) || !pending.add(name)) return;
    loadErrors.remove(name);
    final page = pages[name] ?? 0;
    final owner = widget.chat,
        database = widget.pid,
        revision = widget.revision;
    try {
      final rows = await widget.ask('designPage', {
        ...identity,
        'table': name,
        'page': page,
      });
      if (!mounted ||
          owner != widget.chat ||
          database != widget.pid ||
          revision != widget.revision ||
          (pages[name] ?? 0) != page) {
        return;
      }
      if (data.length >= 6) {
        final victim = data.keys.where((key) => key != selected).firstOrNull;
        if (victim != null) data.remove(victim);
      }
      data[name] = entriesOf(rows);
    } catch (e) {
      if (mounted) loadErrors[name] = '$e';
    } finally {
      pending.remove(name);
      repaint();
    }
  }

  void pageBy(Relation t, int delta) {
    if (editing != null || pending.contains(t.name)) return;
    final next = (pages[t.name] ?? 0) + delta;
    if (next < 0 || next * pageSize >= t.count) return;
    pageOffsets[(t.name, pages[t.name] ?? 0)] = scroll[t.name]?.last ?? 0;
    pages[t.name] = next;
    scroll[t.name] = [
      scroll[t.name]?.first ?? 0,
      pageOffsets[(t.name, next)] ?? 0,
    ];
    data.remove(t.name);
    error = null;
    loadRows(t.name);
    publish();
    repaint();
  }

  List<Json> rowsOf(Relation t) => [
    ...?data[t.name],
    if (!stale)
      for (final op in edits(t.name).where((o) => o['kind'] == 'insert'))
        {'rid': op['id'], 'insert': op, 'data': <String, dynamic>{}},
  ];
  int number(Relation t, int i) {
    final n = data[t.name]?.length ?? 0;
    if (i >= n && t.count < 0) return i - n + 1;
    return i < n
        ? (pages[t.name] ?? 0) * pageSize + i + 1
        : t.count + i - n + 1;
  }

  Json? overlay(Json row) =>
      row['insert'] ?? current.where((o) => o['rid'] == row['rid']).firstOrNull;
  bool get cellActive => editing?['mode'] == 'cell';
  void cancelEditing() {
    keyCheck++;
    checkingKey = false;
    node.unfocus();
    final e = editing;
    if (e != null) {
      ops.removeWhere(
        (o) =>
            o['kind'] == 'insert' &&
            o['id'] == e['rid'] &&
            o['defaults'] != true &&
            (o['patch'] as Map).isEmpty,
      );
    }
    final changed = e?['mode'] == 'cell' && snapshot() != track.value;
    editing = null;
    linking = false;
    exampleError = null;
    choices = null;
    request++;
    error = null;
    if (changed) {
      capture();
      return;
    }
    publish();
    repaint();
  }

  void addRow(Relation t) {
    if (deleting || editing != null) return;

    if (stale) {
      message('Resolve the existing draft before adding rows.');
      return;
    }
    if (current.length >= draftLimit) {
      message('Save the current changes before adding more.');
      return;
    }
    bool editable(Field f) =>
        !f.generated &&
        !f.compositeLink &&
        (f.parent == null || linkedParent(f) != null);
    var index = t.fields.indexWhere((f) => !f.autoKey && editable(f));
    if (index < 0) {
      index = t.fields.indexWhere(editable);
    }
    if (index < 0) {
      message('No column has an editable type.');
      return;
    }
    final op = <String, dynamic>{
      'id': uid(),
      'kind': 'insert',
      'table': t.name,
      'patch': <String, dynamic>{},
    };
    ops.add(op);
    revealing = op['id'];
    final rows = rowsOf(t);
    activateCell(t, rows.last, rows.length - 1, math.max(0, index));
  }

  void deleteRow(Json row) {
    if (stale) return;
    if (editing != null ||
        activeRecord != row["rid"] ||
        row['reason'] != null ||
        deleting) {
      return;
    }
    final previous = overlay(row);
    if (previous == null && current.length >= draftLimit) {
      message('Save up to 64 changes at once.');
      return;
    }
    if (previous != null) ops.remove(previous);
    if (row['insert'] == null) {
      ops.add({
        'kind': 'delete',
        'id': uid(),
        'table': selected,
        'key': row['key'],
        'rid': row['rid'],
        'position': number(
          editableTable(live(selected)!),
          rowsOf(live(selected)!).indexWhere((r) => r['rid'] == row['rid']),
        ),
      });
    }
    activeRecord = null;
    capture();
  }

  // Draft patches use stable field IDs, including for newly added fields.
  // The planner resolves them to checked SQL names at the save boundary.
  Relation editableTable(Relation stored) {
    if (!structure) return stored;
    final projected = fields(stored.name);
    final rebuild = current.any((o) => o['kind'] == 'reshape');
    bool automatic(Json c) {
      final source = stored.fields
          .where((f) => f.name == c['source'])
          .firstOrNull;
      if (!rebuild) return source?.autoKey ?? false;
      // A supported rebuild emits a single declared INTEGER PRIMARY KEY.
      return c['primary'] == true &&
          c['type'] == 'INTEGER' &&
          projected.where((v) => v['primary'] == true).length == 1 &&
          stored.rebuildIssue == null;
    }

    return Relation(
      stored.name,
      stored.sql,
      [
        for (final c in projected)
          Field(
            c['id'],
            c['type'],
            c['primary'] == true,
            c['required'] == true,
            c['ref']?['table'],
            c['ref']?['field'],
            hasDefault:
                stored.fields
                    .where((f) => f.name == c['source'])
                    .firstOrNull
                    ?.hasDefault ==
                true,
            autoKey: automatic(c),
            generated: c['generated'] == true,
            unique: c['primary'] == true || c['unique'] == true,
            compositeLink: c['composite'] == true,
          ),
      ],
      stored.count,
      keys: stored.keys,
    );
  }

  String fieldTitle(Field field) =>
      fields(
        selected!,
      ).where((c) => c['id'] == field.name).firstOrNull?['name'] ??
      field.name;

  String? rowIssue(Relation t, {Json? preview}) {
    final changes = current.toList();
    if (preview != null && preview['changed'] == true) {
      final name = preview['col'];
      final index = changes.indexWhere(
        (v) => (v['kind'] == 'insert' ? v['id'] : v['rid']) == preview['rid'],
      );
      final edited = index < 0
          ? <String, dynamic>{'kind': 'update', 'patch': <String, dynamic>{}}
          : duplicate(changes[index]);
      final Json patch = edited['patch'];
      if (preview['storage'] != null) {
        (edited['storage'] ??= <String, dynamic>{})[name] = preview['storage'];
      }
      switch (preview['valueMode']) {
        case 'omit':
          patch.remove(name);
        case 'null':
          patch[name] = null;
        case 'empty':
          patch[name] = '';
        default:
          patch[name] = preview['picked'] ?? preview['text'];
      }
      if (index < 0) {
        changes.add(edited);
      } else {
        changes[index] = edited;
      }
    }
    if (changes.length > draftLimit) return 'Save up to 64 edits together.';
    for (final change in changes.where(
      (e) => e['kind'] == 'insert' || e['kind'] == 'update',
    )) {
      final Json patch = change['patch'];
      if (change['kind'] == 'insert') {
        if (patch.isEmpty &&
            !(change['defaults'] == true && supportsDefaults(t))) {
          return 'Enter at least one value to add this row.';
        }
        for (final f in t.fields.where(
          (f) =>
              !f.generated &&
              !f.autoKey &&
              (f.key || f.required && !f.hasDefault),
        )) {
          if (patch[f.name] == null) {
            return '${fieldTitle(f)} is required.';
          }
        }
      }
      for (final entry in patch.entries) {
        final f = t.fields.where((c) => c.name == entry.key).firstOrNull;
        if (f == null) return 'The columns have changed. Reopen the draft.';
        if (entry.value == null && (f.required || f.autoKey)) {
          return '${f.name} is required.';
        }
        try {
          typedInput(
            f.type,
            entry.value,
            storage: change['storage']?[entry.key],
          );
        } on DesignIssue catch (e) {
          return '${f.name} · $e';
        }
      }
    }
    return null;
  }

  Widget sheetCell(Relation t, Json row, int i, Json c) {
    final op = overlay(row);
    final String source = c['id'];
    final deleted = op?['kind'] == 'delete' || deleting;
    final patch = op?['patch'] as Map?;
    final edited = patch?.containsKey(source) == true;
    final omitted = !edited && (row['insert'] != null || c['source'] == null);
    final value = edited ? patch![source] : row['data'][source];
    final column = t.getField(source);
    final text = omitted
        ? row['insert'] == null
              ? 'New'
              : column.autoKey
              ? 'Auto'
              : column.hasDefault
              ? 'Default'
              : column.generated
              ? 'Calculated'
              : column.required || column.key
              ? 'Required'
              : 'Unset'
        : display(value);
    final j = t.fields.indexWhere((f) => f.name == source);
    final f = column;
    final active =
        cellActive &&
        editing?['schema'] == widget.schema &&
        editing?['rid'] == row['rid'] &&
        editing?['col'] == source;
    final reason = lockReason(row, f);
    final kind = editorFor(row, f);
    final numberType = kind != 'TEXT';
    final typing = active && editing?['picker'] != true;
    final edit = editing;
    final hint = switch (edit?['valueMode']) {
      'null' => 'SQL NULL',
      'empty' => 'Empty Text',
      'omit' =>
        column.autoKey
            ? 'Auto'
            : column.hasDefault
            ? 'Default'
            : 'Unset',
      _
          when typing &&
              edit?['changed'] == true &&
              kind == 'TEXT' &&
              input.text.isEmpty =>
        'Empty Text',
      _ => !edited && omitted ? text : 'Value',
    };
    final coordinate = '${c["name"]}, row ${number(t, i)}';
    return InlineCell(
      key: ValueKey('${row["rid"]}:$i:${c["id"]}'),
      coordinate: coordinate,
      spoken: omitted ? text : spokenValue(value),
      hint: cellIssue(row, f) == null ? hint : '',
      hasNext: typing && nextCell(t, i, j, 1) != null,
      display: active && !typing && (edit?['changed'] == true)
          ? (edit?['picked'] ?? hint)
          : text,
      numeric: numberType,
      placeholder: omitted || value == null,
      invalid: cellIssue(row, f) != null,
      edited: edited || active && editing?['changed'] == true,
      keyboardType: numberType
          ? TextInputType.numberWithOptions(
              signed: true,
              decimal: kind != 'INTEGER',
            )
          : TextInputType.text,
      multiline: kind == 'TEXT',
      controller: typing ? input : null,
      focusNode: typing ? node : null,
      readOnlyReason: reason,
      deleted: deleted,
      inspect: reason == null
          ? null
          : () => inspect(
              reason,
              label: text,
              exact: omitted ? null : value?.toString(),
            ),
      onActivate: reason == null ? () => activateCell(t, row, i, j) : null,
      onActivateAt:
          reason == null &&
              !omitted &&
              f.parent == null &&
              value != null &&
              text == value.toString()
          ? (offset) => activateCell(t, row, i, j, caret: offset)
          : null,
      onChanged: (s) {
        if (!active || editing == null || !identical(editing, edit)) return;
        editing!.remove('valueMode');
        editing!['text'] = s;
        editing!['changed'] = true;
        restoredEditor = false;
        clearFeedback();
        repaint();
        defer();
      },
      onCommit: () {
        if (identical(editing, edit)) finishCell(t, row, i, f, move: 1);
      },
      onPrevious: () {
        if (identical(editing, edit)) finishCell(t, row, i, f, move: -1);
      },
      onCancel: () {
        if (identical(editing, edit)) cancelEditing();
      },
    );
  }
}
