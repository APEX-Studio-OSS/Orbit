part of 'design.dart';

extension _Columns on DesignerState {
  bool get deleting => current.any((c) => c['kind'] == 'drop');
  String? get columnBarrier {
    if (deleting) return 'Undo the table deletion before editing columns.';
    return null;
  }

  String? get barrier {
    final t = live(selected);
    return t == null ? null : structureBarrier(t, widget.tables);
  }

  void editColumn(Json? column) {
    finish();
    if (editing != null) {
      message('Finish the current edit first.');
      return;
    }
    if (columnBarrier != null) {
      message(columnBarrier!);
      return;
    }
    if (column == null && fields(selected!).length >= 32) {
      message('Use up to 32 columns.');
      return;
    }
    if (stale && creation(selected) == null) {
      message(
        'The database changed. Recheck the pending draft before editing columns.',
      );
      return;
    }
    protectedAction = protectedReason = null;
    final f = column == null ? newColumn() : duplicate(column);
    editing = {
      'mode': 'column',
      ...identity,
      'value': f,
      'new': column == null,
    };
    _formName.value = editValue(f['name']);
    example = null;
    exampleError = null;
    keyCheck++;
    checkingKey = false;
    columns = true;
    linking = false;
    linkTable = null;
    publish();
    repaint();
    requestExample();
  }

  Future<void> toggleRule(Json field, String key, bool value) async {
    final table = live(selected);
    if (value &&
        key == 'primary' &&
        field['source'] != null &&
        table != null &&
        table.count != 0) {
      final record = editing, ticket = ++keyCheck;
      repaint(() {
        checkingKey = true;
        error = null;
      });
      try {
        final checks = entriesOf(
          await widget.ask('keys', {...identity, 'table': table.name}),
        );
        if (!mounted || ticket != keyCheck || record != editing) return;
        final result = checks
            .where((c) => c['field'] == field['source'])
            .firstOrNull;
        if (result == null || result['reason'] != null) {
          message(result?['reason'] ?? 'Check this column again.');
          return;
        }
      } catch (_) {
        if (mounted && ticket == keyCheck && record == editing) {
          message('Could not check saved values. Try again.');
        }
        return;
      } finally {
        if (mounted && ticket == keyCheck) repaint(() => checkingKey = false);
      }
    }
    if (workingColumn == field) changeColumn(() => field[key] = value);
  }

  void changeColumn(VoidCallback change) {
    if (!columnActive) return;
    _columnPast.add(duplicate(workingColumn!));
    if (_columnPast.length > 64) _columnPast.removeAt(0);
    _columnFuture.clear();
    change();
    protectedAction = protectedReason = null;
    restoredEditor = false;
    clearFeedback();
    repaint();
    defer();
  }

  bool travelColumn(bool redo) {
    final from = redo ? _columnFuture : _columnPast;
    if (from.isEmpty) return false;
    (redo ? _columnPast : _columnFuture).add(duplicate(workingColumn!));
    final previous = from.removeLast();
    editing!['value'] = previous;
    _formName.value = editValue(previous['name']);
    linkTable = previous['ref']?['table'];
    keyCheck++;
    clearFeedback();
    requestExample();
    publish();
    repaint();
    return true;
  }

  Future<void> requestExample() async {
    final seq = ++request;
    example = null;
    exampleError = null;
    if (!columnActive) return;
    final Json f = editing!['value'];
    final t = live(selected);
    if (t == null ||
        f['source'] == null ||
        t.fields.where((old) => old.name == f['source']).firstOrNull?.type ==
            f['type']) {
      return;
    }
    try {
      final Json response = await widget.ask('example', {
        ...identity,
        'table': t.name,
        'field': f['source'],
        'type': f['type'],
      });
      if (mounted && request == seq) repaint(() => example = response['text']);
    } catch (e) {
      if (mounted && request == seq) repaint(() => exampleError = e.toString());
    }
  }

  bool compatible(Json f) {
    final Json? ref = f['ref'];
    if (ref == null) return true;
    return widget.tables.any(
      (t) =>
          sqliteDesignKey(t.name) == sqliteDesignKey(ref['table']) &&
          t.fields.any(
            (k) =>
                sqliteDesignKey(k.name) == sqliteDesignKey(ref['field']) &&
                k.unique &&
                sameAffinity(k.type, f['type']),
          ),
    );
  }

  String? requiredIssue(Json f) {
    if (f['source'] != null ||
        (live(selected)?.count ?? 0) <= 0 ||
        (f['required'] != true && f['primary'] != true) ||
        (f['primary'] == true && f['type'] == 'INTEGER')) {
      return null;
    }
    final name = f['name'].toString().trim();
    final rule = f['required'] == true ? 'Required' : 'Primary Key';
    return 'Add ${name.isEmpty ? "this column" : name} as optional, fill it, then turn on $rule.';
  }

  String? columnIssue(Json f) {
    if (live(selected) != null && editing?['schema'] != widget.schema) {
      return 'The schema changed. Recheck this draft first.';
    }
    final others = fields(selected!).where((old) => old['id'] != f['id']);
    final problem = nameIssue(f['name']);
    if (problem != null) return problem;
    final clash = duplicateName([...others, f]);
    if (clash != null &&
        others.any(
          (old) =>
              sqliteDesignKey(old['name'].trim()) ==
              sqliteDesignKey(f['name'].trim()),
        )) {
      return clash;
    }
    if (f['primary'] == true &&
        others.any((o) => o['primary'] == true) &&
        barrier == null) {
      return 'Keep one primary key. Clear the previous one first.';
    }
    final refIssue = linkValidation(f);
    if (refIssue != null) return refIssue;
    final required = requiredIssue(f);
    if (required != null) return required;
    if (exampleError != null) return exampleError;
    final source = live(
      selected,
    )?.fields.where((field) => field.name == f['source']).firstOrNull;
    if (source != null && source.type != f['type'] && example == null) {
      return 'Reading a stored value…';
    }
    return null;
  }

  void acceptColumn({bool remove = false}) {
    if (!columnActive || checkingKey) return;
    if (!remove && !hasFieldChange) {
      editing = null;
      linking = false;
      publish();
      repaint();
      return;
    }
    final Json f = duplicate(editing!['value']);
    final values = fields(selected!);
    final i = values.indexWhere((v) => v['id'] == f['id']);
    if (i < 0 && editing!['new'] != true) {
      message('This column changed. Reopen it.');
      return;
    }
    if (remove) {
      // Keep the last valid edited definition available to Undo. This
      // only changes the draft and never dispatches a database operation.
      if (columnIssue(f) == null &&
          (i < 0 || jsonEncode(values[i]) != jsonEncode(f))) {
        acceptColumn();
        if (columnActive) return;
        final updated = fields(selected!);
        if (updated.length <= 1 || !updated.any((c) => c['id'] == f['id'])) {
          return;
        }
        updated.removeWhere((c) => c['id'] == f['id']);
        stageFields(updated);
        return;
      }
      if (i < 0) {
        cancelEditing();
        return;
      }
      if (values.length <= 1) {
        message('Keep at least one column.');
        return;
      }
      values.removeAt(i);
    } else {
      f['name'] = f['name'].trim();
      final issue = columnIssue(f);
      if (issue != null) {
        message(issue);
        return;
      }
      if (i == -1) {
        values.add(f);
      } else {
        values[i] = f;
      }
    }
    stageFields(values);
  }

  /// Keep a single projected definition. Prefer SQLite's native ALTER for
  /// one simple addition or rename so dependent objects stay attached.
  void stageFields(List<Json> values) {
    if (live(selected) != null &&
        (stale || editing != null && editing?['schema'] != widget.schema)) {
      message('The database changed. Reopen the column before continuing.');
      return;
    }
    final op = creation(selected);
    if (op != null) {
      op['fields'] = values;
      keepBuilder(op);
    } else {
      if (columnBarrier != null) {
        message(columnBarrier!);
        return;
      }
      final t = live(selected)!;
      final original = fieldModels(t);
      final same = values.where((v) => v['source'] != null).toList();
      final added = values.where((v) => v['source'] == null).toList();
      final removed = same.length != original.length;
      final changed = same
          .where(
            (f) => !original.any(
              (o) =>
                  o['source'] == f['source'] && jsonEncode(o) == jsonEncode(f),
            ),
          )
          .toList();
      final Json next = {'id': uid(), 'table': t.name};
      if (!removed &&
          changed.isEmpty &&
          added.length == 1 &&
          added.first['primary'] != true &&
          added.first['unique'] != true &&
          added.first['ref'] == null) {
        next.addAll({'kind': 'add', 'fields': added});
      } else if (!removed &&
          added.isEmpty &&
          changed.length == 1 &&
          original.any(
            (o) =>
                jsonEncode({...o, 'name': changed.single['name']}) ==
                jsonEncode(changed.single),
          )) {
        next.addAll({
          'kind': 'rename',
          'field': changed.single['source'],
          'name': changed.single['name'],
        });
      } else if (changed.isNotEmpty || added.isNotEmpty || removed) {
        if (barrier != null) {
          message(barrier!);
          return;
        }
        next.addAll({'kind': 'reshape', 'fields': values});
      }
      final kept = values.map((f) => f['id']).toSet();
      if (current
          .where(isRowOp)
          .any(
            (r) =>
                (r['patch'] as Map?)?.keys.any((k) => !kept.contains(k)) ==
                true,
          )) {
        message(
          'This column contains pending cell edits. Undo them before removing the column.',
        );
        return;
      }
      ops.removeWhere(
        (o) =>
            ownerOf(o) == t.name &&
            !isRowOp(o) &&
            !(o['kind'] == 'rename' && o['field'] == null),
      );
      if (next['kind'] != null) ops.add(next);
    }
    editing = null;
    linking = false;
    if (_view != _View.table) _show(_View.table);
    capture();
    if (op == null) loadRows(selected!);
  }

  Future<String?> pickType(String selectedType) async {
    if (pickingType || saving) return null;
    final ticket = generation, id = selected;
    repaint(() => pickingType = true);
    try {
      final anchor = typeAnchor.currentContext;
      if (anchor == null) return null;
      final chosen = await orbitMenu<String>(anchor, [
        for (final item in typeGuide.entries)
          OrbitChoice(
            item.key,
            switch (item.key) {
              'INTEGER' => 'Whole Number',
              'REAL' => 'Decimal Number',
              _ => item.value.first,
            },
            sqliteAffinity(selectedType) == item.key
                ? OrbitGlyph.check
                : OrbitGlyph.column,
          ),
      ], title: 'Column Type');
      if (!mounted ||
          generation != ticket ||
          selected != id ||
          chosen == null) {
        return null;
      }
      return sqliteAffinity(selectedType) == chosen ? selectedType : chosen;
    } finally {
      if (mounted) repaint(() => pickingType = false);
    }
  }

  void explainProtection(String action, String reason) {
    repaint(() {
      protectedAction = protectedAction == action ? null : action;
      protectedReason = reason;
    });
  }

  Widget protection(String action) =>
      issueLine(protectedAction == action ? protectedReason : null);

  Widget columnPanel() {
    final Json f = editing!['value'];

    final limit = barrier;
    final locked = limit != null && f['source'] != null;
    final String kind = f['type'];
    final conflict = sessionState.conflict;
    final required =
        requiredIssue(f) ??
        (conflict?.action == RecoveryAction.reviewRequired &&
                conflict?.selection.field == f['id'] &&
                f['required'] == true
            ? conflict?.reason
            : null);
    final issue = columnIssue(f);
    final t = live(selected);
    final was = t?.fields.where((c) => c.name == f['source']).firstOrNull;
    final converting = was != null && was.type != kind;
    final otherKey = fields(
      selected!,
    ).where((c) => c['id'] != f['id'] && c['primary'] == true).firstOrNull;
    final ownsKey = fields(
      selected!,
    ).any((other) => other['id'] != f['id'] && other['primary'] == true);
    final linkIssue = linkValidation(f);
    Widget rule(
      String key,
      String title, {
      String? detail,
      bool enabled = true,
    }) {
      final checked = f[key] == true;
      final canToggle = enabled && !locked && !checkingKey;
      final reason = locked || (limit != null && key != 'required')
          ? limit
          : detail ??
                (checked || key != 'unique'
                    ? null
                    : 'A primary key is already unique.');
      return Column(
        children: [
          MergeSemantics(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              minTileHeight: 48,
              title: Text(title, style: const TextStyle(fontSize: 14)),
              onTap: canToggle
                  ? () => toggleRule(f, key, !checked)
                  : reason == null
                  ? null
                  : () => explainProtection(key, reason),
              trailing: ExcludeFocus(
                child: IgnorePointer(
                  child: Transform.scale(
                    scale: .80,
                    child: Switch(
                      value: checked,
                      onChanged: canToggle
                          ? (v) => toggleRule(f, key, v)
                          : null,
                    ),
                  ),
                ),
              ),
            ).responsive(),
          ),
          protection(key),
        ],
      );
    }

    final separator = Divider(height: 1, color: line(context));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (nameIssue(f['name']) == null &&
            !(issue?.contains('same column') ?? false))
          issueLine(
            (required != null && (issue ?? error) == required) ||
                    (linkIssue != null && issue == linkIssue)
                ? null
                : issue ?? error,
          ),
        label('Type'),
        Surface(
          radius: 16,
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            key: typeAnchor,
            title: Text(friendlyType(kind), style: strong),
            trailing: chevron(pickingType),
            onTap: locked
                ? () => explainProtection('type', limit)
                : () async {
                    final original = editing;
                    final value = await pickType(kind);
                    if (!mounted ||
                        value == null ||
                        !identical(editing, original) ||
                        value == kind) {
                      return;
                    }
                    changeColumn(() => f['type'] = value);
                    requestExample();
                  },
          ).responsive(),
        ),
        protection('type'),
        if (converting && example != null) note(example!),
        if (exampleError != null)
          TextButton(
            onPressed: requestExample,
            child: const Text('Try Again'),
          ).responsive(),
        if (checkingKey)
          const LinearProgressIndicator(
            semanticsLabel: 'Checking for missing or duplicate values',
          ),
        label('Rules'),
        Column(
          children: [
            rule(
              'primary',
              'Primary Key',
              enabled: limit == null && (!ownsKey || f['primary'] == true),
              detail: ownsKey && f['primary'] != true && !locked
                  ? '${otherKey!["name"]} is already the primary key.'
                  : null,
            ),
            if (f['required'] != true) issueLine(required),
            KeyedSubtree(
              key: anchor(('required', f['id'])),
              child: rule('required', 'Required'),
            ),
            if (f['required'] == true) issueLine(required),
            rule(
              'unique',
              'Unique',
              enabled:
                  limit == null &&
                  (f['primary'] != true || f['unique'] == true),
            ),
          ],
        ),
        if (f['source'] == null &&
            kind == 'INTEGER' &&
            f['primary'] == true &&
            (t?.count ?? 0) > 0)
          note(
            'Orbit will fill ${amount(t!.count, "row")} with their existing SQLite row IDs.',
          ),
        separator,
        linkControls(f, limit, linkIssue),
        if (was?.hasDefault == true) ...[
          separator,
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Default Value'),
            subtitle: SelectableText(
              was!.defaultSql ?? 'Stored database default',
            ),
          ),
        ],
      ],
    );
  }

  void editTable() {
    if (stale) {
      message('Recheck the pending draft before editing the table.');
      return;
    }
    _formName.value = editValue(title(selected!));
    editing = {
      'mode': 'rename',
      ...identity,
      'value': <String, dynamic>{'name': _formName.text},
    };
    publish();
    repaint();
  }

  String? deletionBlock(String id) {
    if (checkingKey) return 'Wait for the key check to finish.';
    if (hasFieldChange ||
        editingName != null ||
        current.isNotEmpty ||
        detached.any((entry) => entry['table'] == id)) {
      return 'Finish or undo the edits to this table first.';
    }
    if (ops.length >= draftLimit) return 'Save other edits first.';
    for (final other in widget.tables) {
      if (other.name == id) continue;
      for (final field in other.fields) {
        if (field.parent != null &&
            sqliteDesignKey(field.parent!) == sqliteDesignKey(id)) {
          return '${other.name}.${field.name} references this table.';
        }
      }
    }
    // A drop only checks references. Work on copies so staging can never
    // change another draft, even if the reference mapper evolves.
    try {
      mapReferences(
        {'kind': 'drop', 'table': id},
        [
          for (final op in ops) duplicate(op),
          if (blank != null) duplicate(blank!),
        ],
      );
    } on Problem catch (e) {
      return e.message;
    }
    return null;
  }

  void stageTable(bool remove) {
    final t = live(selected);
    if (t == null ||
        stale ||
        saving ||
        deleting ||
        sessionState.phase == EditPhase.outcomeUnknown) {
      return;
    }
    if (remove) {
      final issue = deletionBlock(t.name);
      if (issue != null) {
        repaint(() => deletionIssue = issue);
        showAnchor(('feedback', t.name));
        return;
      }
      FocusManager.instance.primaryFocus?.unfocus();
      linking = false;
      submitted = false;
      ops.add({'id': uid(), 'kind': 'drop', 'table': t.name});
    } else {
      if (!renaming ||
          editing?['schema'] != widget.schema ||
          editing?['revision'] != widget.revision) {
        return;
      }
      final name = _formName.text.trim();
      if (tableIssue(name, original: t.name) != null) return;
      ops.removeWhere(
        (o) =>
            ownerOf(o) == t.name && o['kind'] == 'rename' && o['field'] == null,
      );
      if (name != t.name) {
        ops.add({'id': uid(), 'kind': 'rename', 'table': t.name, 'name': name});
      }
    }
    editing = null;
    if (_view != _View.table) _show(_View.table);
    capture();
  }
}
