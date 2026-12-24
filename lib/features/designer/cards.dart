part of 'design.dart';

extension _Cards on DesignerState {
  String fieldSummary(Json field) {
    final String type = field['type'] ?? '';
    return [
      friendlyType(type),
      if (field['required'] == true) 'Required',
      if (field['primary'] == true) 'Primary Key',
      if (field['unique'] == true) 'Unique',
      if (field['ref'] != null) 'Linked',
    ].join(' • ');
  }

  Widget mapCard(String id, int index) {
    final list = fields(id);
    final saved = live(id)?.count;
    final pending = edits(id);
    final dirty =
        pending.isNotEmpty || detached.any((item) => item['table'] == id);
    final count = saved == null || saved < 0 || stale
        ? saved
        : saved +
              pending.where((op) => op['kind'] == 'insert').length -
              pending.where((op) => op['kind'] == 'delete').length;
    final units = count == null
        ? 'Draft'
        : count < 0
        ? 'Count unknown'
        : amount(count, 'Row');
    final status = units;
    final more = expanded.contains(id);
    final active = moving == id || selected == id;
    return Semantics(
      sortKey: OrdinalSortKey(index.toDouble()),
      container: true,
      child: Material(
        color: panel(context),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: active ? accent : line(context),
            width: active ? 1.5 : 1,
          ),
        ),
        child: OrbitInk(
          onTap: () => open(id),
          child: Column(
            children: [
              Ink(
                color: active || dirty ? highlight : tint(context),
                height: headerHeight,
                child: Row(
                  children: [
                    const SizedBox(width: 12),
                    OrbitIcon(OrbitGlyph.table, color: accent, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title(id),
                        style: strong.copyWith(fontSize: 15),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (dirty && count != null) ...[
                      const DraftDot(),
                      const SizedBox(width: 5),
                    ],
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: width * .36),
                      child: Tooltip(
                        message: status,
                        child: Text(
                          status,
                          style: small,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    grip(id),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              for (final f in list.take(more ? list.length : 6))
                SizedBox(
                  height: fieldHeight,
                  child: OrbitInk(
                    onTap: () => fieldDetails(id, f),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: f == list.first
                          ? null
                          : BoxDecoration(
                              border: Border(
                                top: BorderSide(
                                  color: line(context).withValues(alpha: .62),
                                ),
                              ),
                            ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            f['name'] == '' ? 'Column' : f['name'],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                          Text(
                            fieldSummary(f),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: small.copyWith(fontSize: 12, height: 1.3),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (list.length > 6)
                SizedBox(
                  height: 48,
                  child: TextButton(
                    onPressed: () => repaint(() {
                      if (more) {
                        expanded.remove(id);
                      } else {
                        expanded.add(id);
                      }
                      routeKey = null;
                    }),
                    child: Text(
                      more ? 'Show Less' : '+ ${list.length - 6} more',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ).responsive(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> fieldDetails(String id, Json f) async {
    if (inspecting || !canInspect) return;
    final origin = connectionContext;
    final String field = f['id'];
    final link = connectionFor(id, field);
    if (f['ref'] != null && link == null) {
      connectionUnavailable();
      return;
    }
    inspecting = true;
    bool? openLink;
    try {
      openLink = await showOrbitSheet<bool>(
        context: context,
        builder: (c) => OrbitSheetFrame(
          title: title(id),
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(f['name'], style: strong),
              Text(fieldSummary(f), style: small),
              if (link != null)
                Text('References ${link.parentName}.${link.keyName}'),
            ],
          ),
          actions: [
            if (link != null) ...[
              cancelAction(c),
              primary('View Connection', () => closeOrbitSheet(c, true)),
            ] else
              primary('Close', () => closeOrbitSheet(c)),
          ],
        ),
      );
    } finally {
      inspecting = false;
    }
    if (!mounted || openLink != true || link == null) return;
    if (!canInspect ||
        origin != connectionContext ||
        connectionFor(id, field) != link) {
      connectionUnavailable();
      return;
    }
    await inspectConnection(link);
  }

  void keepBuilder(Json op) {
    if (blankTable(op)) {
      ops.remove(op);
      blank = op;
    } else if (blank == op) {
      blank = null;
      ops.add(op);
    }
  }

  void finishName() {
    final key = editingName;
    if (key == null) return;
    editingName = null;
    final op = creation(selected);
    if (op == null) return;
    final item = key == 'table'
        ? op
        : columnsOf(op).where((f) => f['id'] == key).firstOrNull;
    if (item == null) return;
    final field = key == 'table' ? 'table' : 'name';
    final String name = item[field];
    if (name.trim() != name) {
      item[field] = name.trim();
    }
    keepBuilder(op);
    capture();
  }

  void typeName(Json op, Json? field, String value) {
    final String key = field?['id'] ?? 'table';
    if (editingName != null && editingName != key) finishName();
    editingName = key;
    if (field == null) {
      op['table'] = value;
    } else {
      field['name'] = value;
    }
    keepBuilder(op);
    invalidate();
    routeKey = null;
    defer();
    repaint();
  }

  FocusNode focusFor(String id) =>
      _builderFocus.putIfAbsent(id, () => FocusNode());
  void appendField(Json op) {
    final existing = columnsOf(
      op,
    ).where((f) => f['name'].trim().isEmpty).firstOrNull;
    if (existing != null) {
      final node = focusFor(existing['id']);
      node.requestFocus();
      if (node.context != null) {
        Scrollable.ensureVisible(node.context!, alignment: .45);
      }
      return;
    }
    if (columnsOf(op).length >= 32) {
      message('Use up to 32 columns.');
      return;
    }
    finish();
    final f = newColumn();
    op['fields'] = [...columnsOf(op), f];
    keepBuilder(op);
    capture();
    revealing = f['id'];
    showAnchor(f['id'], focus: focusFor(f['id']));
  }

  String? tableIssue(String value, {String? original}) {
    final issue = nameIssue(value);
    if (issue != null) return issue;
    final key = sqliteDesignKey(value.trim());
    if (key.startsWith('sqlite_')) {
      return 'SQLite reserves names starting with sqlite_. Choose another name.';
    }
    if (widget.tables.any(
          (t) => t.name != original && sqliteDesignKey(t.name) == key,
        ) ||
        creations.any(
          (o) =>
              o['id'] != selected && sqliteDesignKey(o['table'].trim()) == key,
        )) {
      return 'A table named ${value.trim()} already exists. Choose a different name.';
    }
    return null;
  }

  String? builderIssue(Json op) {
    final list = columnsOf(op);
    if (list.length > 32) return 'Use up to 32 columns.';
    if (widget.tables.length >= 32) {
      return 'Each database can hold up to 32 tables.';
    }
    final conflict = duplicateName(list);
    if (conflict != null) return conflict;
    final issue = tableIssue(op['table']);
    if (issue != null) {
      return op['table'].trim().isEmpty
          ? 'Name your table to continue.'
          : issue;
    }
    if (list.where((f) => f['primary'] == true).length > 1) {
      return 'Choose one primary key.';
    }
    if (list.isEmpty || list.any((f) => f['name'].trim().isEmpty)) {
      return 'Name each column.';
    }
    for (final f in list) {
      final rule = nameIssue(f['name']);
      if (rule != null) return rule;
      if (!compatible(f)) {
        return 'Save the referenced key for ${f["name"]} first.';
      }
    }
    return null;
  }
}
