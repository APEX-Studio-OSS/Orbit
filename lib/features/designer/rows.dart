part of 'design.dart';

extension _Records on DesignerState {
  List<Widget> recordCards(Relation t, List<Json> list) {
    final name = t.name, rows = rowsOf(t);
    final issue = loadErrors[name];
    if (issue != null) {
      return [
        note(
          issue,
          bad: true,
          actions: soft('Try Again', () {
            loadRows(name);
            repaint();
          }),
        ),
      ];
    }
    if (data[name] == null) return [gap, const LinearProgressIndicator()];
    int count(String kind) => current.where((o) => o['kind'] == kind).length;
    final summary = [
      if (t.count < 0)
        'Count unavailable'
      else if (t.count > 0)
        '${t.count} saved',
      if (count('insert') > 0) '${count("insert")} new',
      if (count('update') > 0) '${count("update")} edited',
      if (count('delete') > 0) '${count("delete")} pending removal',
    ].join(' · ');
    final page = pages[name] ?? 0;
    return [
      if (summary.isNotEmpty || rows.isNotEmpty)
        Row(
          children: [
            Expanded(child: Text(summary, style: small)),
            if (rows.isNotEmpty)
              action(OrbitGlyph.table, 'Compare Rows', () {
                if (settle()) _show(_View.compare);
              }),
          ],
        ),
      if (count('insert') > 0 &&
          t.fields.length == 1 &&
          t.fields.single.autoKey)
        note('Enter an unused ID or choose Use Defaults for an automatic ID.'),
      if (t.count > pageSize)
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            action(
              OrbitGlyph.back,
              'Previous Rows',
              page > 0
                  ? () {
                      if (settle()) pageBy(t, -1);
                    }
                  : null,
            ),
            Flexible(
              child: Text(
                '${page + 1} / ${(t.count / pageSize).ceil()}',
                style: small,
              ),
            ),
            action(
              OrbitGlyph.forward,
              'Next Rows',
              (page + 1) * pageSize < t.count
                  ? () {
                      if (settle()) pageBy(t, 1);
                    }
                  : null,
            ),
          ],
        ),
      for (final (i, r) in rows.indexed)
        if (overlay(r)?['kind'] != 'delete') recordCard(t, list, r, i),
      if (!stale && !deleting) addCard(false, () => appendRecord(t)),
    ];
  }

  String valueOf(Json r, Field f) {
    final patch = overlay(r)?['patch'] as Map?;
    if (patch?.containsKey(f.name) == true) return display(patch![f.name]);
    if (r['insert'] != null) {
      return f.autoKey
          ? 'Auto'
          : f.hasDefault
          ? 'Default'
          : f.generated
          ? 'Calculated'
          : f.key || f.required
          ? '—'
          : 'Unset';
    }
    return display(r['data'][f.name]);
  }

  Widget recordCard(Relation t, List<Json> list, Json row, int i) {
    final String rid = row['rid'];
    final open =
            activeRecord == rid &&
            (row["reason"] == null || inspectedIndex == i),
        n = number(t, i);
    final reason = lockReason(row);
    final needsKey =
        reason != null &&
        row['insert'] == null &&
        t.keys.isEmpty &&
        !structure &&
        !stale &&
        !deleting;
    final title = t.fields
        .where(
          (f) =>
              editorFor(row, f) == 'TEXT' &&
              !['—', 'Unset', 'Required', 'NULL', ''].contains(valueOf(row, f)),
        )
        .firstOrNull;
    final key = t.fields.where((f) => f.key).firstOrNull;
    final summary = [
      if (key != null) '${fieldTitle(key)} ${valueOf(row, key)}',
      for (final f in t.fields.where((v) => v != key && v != title).take(2))
        '${fieldTitle(f)} ${valueOf(row, f)}',
    ].join(' · ');
    return itemCard(
      rid,
      ValueKey((rid, row['reason'] == null ? null : i)),
      Column(
        children: [
          ListTile(
            key: anchor(('row', rid, i)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            leading: title == null
                ? null
                : Text('$n', style: small, semanticsLabel: 'Row $n'),
            title: Text(
              title == null ? 'Row $n' : valueOf(row, title),
              style: strong,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OrbitSwap(
                  identity: summary,
                  child: Text(
                    summary,
                    style: small,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (reason != null && !needsKey)
                  Text('Read only · $reason', style: small)
                else if (!open && sessionState.conflict?.selection.row == rid)
                  issueLine(sessionState.conflict?.reason),
              ],
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (overlay(row) != null) ...[
                  const DraftDot(),
                  const SizedBox(width: 8),
                ],
                chevron(open),
              ],
            ),
            onTap: () {
              if (reason != null && cellActive) {
                inspect(reason);
                return;
              }
              if (!settle()) return;
              repaint(() {
                inspectedIndex = i;
                activeRecord = open ? null : rid;
              });
            },
          ).responsive(),
          OrbitExpansion(
            child: !open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (sessionState.conflict?.selection.row == rid &&
                            sessionState.conflict?.selection.field == null)
                          issueLine(sessionState.conflict?.reason),
                        if (needsKey) ...[
                          Text(
                            barrier ??
                                'Editing a saved row needs a unique key.',
                            style: small,
                          ),
                          if (barrier == null && columnBarrier == null)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                onPressed: () {
                                  if (settle()) chooseKey();
                                },
                                child: const Text('Choose Key'),
                              ).responsive(),
                            ),
                        ],
                        for (final (j, field) in t.fields.indexed) ...[
                          label(
                            '${fieldTitle(field)}${!field.generated && (field.required || field.key && !field.autoKey) ? " *" : ""}  ·  ${friendlyType(field.type)}',
                          ),
                          SizedBox(
                            key: anchor((rid, field.name, i)),
                            height: math.max(
                              50,
                              MediaQuery.textScalerOf(context).scale(14) *
                                      (editorFor(row, field) == 'TEXT'
                                          ? 3.4
                                          : 1.7) +
                                  16,
                            ),
                            child: sheetCell(t, row, i, list[j]),
                          ),
                          issueLine(cellIssue(row, field)),
                          if (lockReason(row, field) != null && reason == null)
                            Text(lockReason(row, field)!, style: small),
                          if (cellActive &&
                              editing!['rid'] == rid &&
                              editing!['col'] == field.name)
                            cellBar(t, row, i, field),
                        ],
                        if (reason == null)
                          deletePill('Delete Row', 'Delete Row $n', () {
                            if (row['insert'] != null) {
                              discardInsert(rid);
                              return;
                            }
                            if (!settle()) return;
                            final currentRow = rowsOf(
                              t,
                            ).where((item) => item['rid'] == rid).firstOrNull;
                            if (currentRow != null &&
                                lockReason(currentRow) == null) {
                              deleteRow(currentRow);
                            }
                          }),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget comparison(Relation stored) {
    final t = editableTable(stored),
        name = t.name,
        rows = rowsOf(t),
        list = fields(name),
        visiblePage = pages[name];
    Widget cell(String value, {bool header = false, bool numeric = false}) =>
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: numeric
              ? AlignmentDirectional.centerEnd
              : AlignmentDirectional.centerStart,
          decoration: BoxDecoration(
            color: header ? tint(context) : panel(context),
            border: Border.all(color: line(context), width: .5),
          ),
          child: Tooltip(
            message: value,
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: header ? strong : null,
            ),
          ),
        );
    bool numeric(int j, [int? i]) => i == null
        ? !{'BLOB', 'TEXT'}.contains(sqliteAffinity(list[j]['type']))
        : editorFor(rows[i], t.fields[j]) != 'TEXT';
    return screen(
      top('Compare Rows', title(name), database: false),
      SheetViewport(
        key: sheet,
        rows: rows.length,
        rowId: (i) => rows[i]['rid'],
        draftRow: (i) => rows[i]['insert'] != null,
        deleted: (i) => overlay(rows[i])?['kind'] == 'delete',
        signature: jsonEncode(list),
        sampleKey: (widget.pid, name, pages[name], data[name]),
        columns: [
          for (final column in list)
            OrbitGridColumn(
              column['name'],
              (data[name] ?? const <Json>[])
                  .take(8)
                  .map((r) => display(r['data'][column['source']])),
              type: sqliteAffinity(column['type']),
              marks: ruleGlyphs(column).length,
              keyField: column['primary'] == true,
            ),
        ],
        initial: scroll[name] ?? const [0, 0],
        active: null,
        onScroll: (v) {
          if (mounted &&
              selected == name &&
              pages[name] == visiblePage &&
              _view == _View.compare) {
            scroll[name] = v;
            defer();
          }
        },
        header: (j) => cell(list[j]['name'], header: true, numeric: numeric(j)),
        gutter: (i) => cell(i < 0 ? '#' : '${number(t, i)}', header: true),
        cell: (i, j) =>
            cell(valueOf(rows[i], t.fields[j]), numeric: numeric(j, i)),
      ),
      const SizedBox.shrink(),
    );
  }
}
