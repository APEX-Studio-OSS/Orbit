part of 'design.dart';

/// One draft owner and one live input across the two sections. Folding a
/// card can stage local edits but never enters the database commit path.
extension _Editor on DesignerState {
  bool get columnActive => editing?['mode'] == 'column';
  bool get renaming => editing?['mode'] == 'rename';
  Json? get workingColumn => columnActive ? editing!['value'] : null;
  List<Json> get projected {
    final list = fields(selected!);
    final work = workingColumn;
    if (work != null) {
      final i = list.indexWhere((v) => v['id'] == work['id']);
      if (i >= 0) {
        list[i] = work;
      } else if (editing!['new'] == true) {
        list.add(work);
      }
    }
    return list;
  }

  // Opening a card is view state. Only an actual change is recoverable work.
  bool get hasFieldChange {
    final edit = editing;
    if (edit == null) return false;
    if (cellActive) return edit['changed'] == true || edit['insert'] == true;
    if (renaming) return edit['value']['name'] != title(selected!);
    if (!columnActive || edit['new'] == true || selected == null || stale) {
      return true;
    }
    final value = workingColumn!;
    final old = fields(
      selected!,
    ).where((f) => f['id'] == value['id']).firstOrNull;
    return old == null || jsonEncode(old) != jsonEncode(value);
  }

  bool settle() {
    finish();
    if (cellActive) {
      final t = editableTable(live(selected)!);
      final rows = rowsOf(t);
      final i = rows.indexWhere((r) => r['rid'] == editing!['rid']);
      final f = t.fields.where((v) => v.name == editing!['col']).firstOrNull;
      return i >= 0 && f != null && finishCell(t, rows[i], i, f);
    }
    if (columnActive) {
      acceptColumn();
    }
    if (renaming) {
      stageTable(false);
    }
    return editing == null;
  }

  // A partially composed number or invalid declaration must survive Back,
  // even when it cannot yet become a patch. Recovery never uses a row index.
  void parkEdit() {
    if (editing == null) return;
    if (cellActive) {
      editing!
        ..['caret'] = input.selection.extentOffset
        ..['anchor'] = input.selection.baseOffset;
    } else if (renaming || columnActive) {
      editing!['caret'] = _names[nameKey(editing!)]?.selection.extentOffset;
    }
    detached.add({
      'table': selected,
      'editing': duplicate(editing!),
      'resume': true,
    });
    editing = null;
  }

  void recoverField(String id, {String? linkField}) {
    final item = detached
        .where(
          (v) =>
              v['resume'] == true &&
              v['table'] == id &&
              (linkField == null ||
                  v['editing']?['mode'] == 'column' &&
                      v['editing']?['value']?['id'] == linkField) &&
              v['editing']?['schema'] == widget.schema &&
              v['editing']?['revision'] == widget.revision,
        )
        .firstOrNull;
    if (item == null || stale) return;
    detached.remove(item);
    editing = item['editing'];
    columns = !cellActive;
    if (cellActive) {
      final e = editing!;
      activeRecord = e['rid'];
      final String text = e['text'];
      input.value = editValue(text, caret: e['caret']);
      if (e['insert'] == true && !ops.any((o) => o['id'] == e['rid'])) {
        ops.add({
          'kind': 'insert',
          'id': e['rid'],
          'table': id,
          'patch': <String, dynamic>{},
        });
      }
    } else {
      restoreName(editing!);
      requestExample();
    }
    publish();
  }

  ScrollController get sectionScroll => columns ? _builderScroll : _rowScroll;
  void rememberOffset() {
    if (selected == null) return;
    sections[selected!] = columns;
    if (sectionScroll.hasClients) {
      sectionOffsets[(selected!, columns)] = sectionScroll.offset;
    }
  }

  void restoreOffset() {
    final owner = selected, tab = columns;
    later(() {
      if (owner != null &&
          owner == selected &&
          tab == columns &&
          sectionScroll.hasClients) {
        sectionScroll.jumpTo(
          (sectionOffsets[(owner, tab)] ?? 0).clamp(
            0,
            sectionScroll.position.maxScrollExtent,
          ),
        );
      }
    });
  }

  void section(bool value) {
    if (columns == value) return;
    if (!value && columnActive) {
      if (checkingKey) return;
      // Keep an incomplete declaration in the session while browsing rows.
      if (columnIssue(workingColumn!) == null) settle();
      linking = false;
    }
    rememberOffset();
    final hadEdit = cellActive || columnActive;
    FocusManager.instance.primaryFocus?.unfocus();
    finish();
    repaint(() => columns = value);
    restoreOffset();
    if (hadEdit && (value == columnActive)) {
      if (columnActive) {
        final id = workingColumn!['id'];
        showAnchor(id, focus: focusFor(id));
      } else {
        final row = editing!['rid'];
        final i = rowsOf(
          editableTable(live(selected)!),
        ).indexWhere((r) => r['rid'] == row);
        if (i >= 0) {
          showAnchor((
            row,
            editing!['col'],
            i,
          ), focus: editing!['picker'] == true ? null : node);
        }
      }
    }
    publish();
  }

  GlobalKey anchor(Object id) => anchors.putIfAbsent(id, GlobalKey.new);
  // Flutter paints selection handles in the route overlay, above the header.
  // The scroll observer tracks the live caret. Retire focus once the active
  // selection crosses the measured editor bounds, without submitting it.
  bool trackSelection(ScrollNotification event, double dock) {
    if (event.depth != 0 ||
        event.metrics.axis != Axis.vertical ||
        event is! ScrollUpdateNotification ||
        checkingOverlay) {
      return false;
    }
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null ||
        focus != node &&
            focus != _titleFocus &&
            !_builderFocus.values.contains(focus)) {
      return false;
    }
    checkingOverlay = true;
    later(() {
      checkingOverlay = false;
      if (_view != _View.table || !focus.hasPrimaryFocus) return;
      final box = editorViewport.currentContext?.findRenderObject();
      final field = focus.context?.findRenderObject();
      if (box is! RenderBox ||
          field is! RenderBox ||
          !field.attached ||
          !box.attached ||
          !field.hasSize ||
          !box.hasSize) {
        return;
      }
      final top =
          field.localToGlobal(Offset.zero).dy -
          box.localToGlobal(Offset.zero).dy;
      final bottom = top + field.size.height;
      if (top >= -1 && bottom <= box.size.height - dock + 4) return;
      final editable = focus.context
          ?.findAncestorStateOfType<EditableTextState>();
      editable?.hideToolbar();
      // Auto-scroll and insertion layout may start with the focused field
      // outside the viewport. Only a deliberate scroll away should end IME
      // ownership; an in-flight reveal must be allowed to finish.
      if (event.dragDetails != null &&
          (top < 0 || top >= box.size.height - dock || bottom <= 0)) {
        publish();
        focus.unfocus();
      }
    });
    return false;
  }

  void showAnchor(Object id, {FocusNode? focus}) {
    final owner = selected;
    later(() {
      if (owner != selected || _view != _View.table) return;
      if (id is (String, String, int) &&
          id.$1 != activeRecord &&
          id.$1 != 'row') {
        return;
      }
      final c = anchors[id]?.currentContext;
      if (c == null) return;
      focus?.requestFocus();
      Scrollable.ensureVisible(
        c,
        alignment: MediaQuery.viewInsetsOf(context).bottom > 0 ? .38 : .26,
        duration: OrbitMotion.selection(context),
        curve: OrbitMotion.ease,
      );
    });
  }

  void appendColumn() {
    if (columnActive && workingColumn!['name'].trim().isEmpty) {
      final id = workingColumn!['id'];
      showAnchor(id, focus: focusFor(id));
      return;
    }
    if (!settle()) return;
    final op = creation(selected);
    if (op != null) {
      appendField(op);
      return;
    }
    editColumn(null);
    if (columnActive) {
      revealing = workingColumn!['id'];
      showAnchor(workingColumn!['id'], focus: focusFor(workingColumn!['id']));
    }
  }

  String? get formIssue {
    if (checkingKey) return 'Checking the key…';
    if (columnActive) return columnIssue(workingColumn!);
    if (renaming) return tableIssue(_formName.text, original: selected);
    if (cellActive) {
      return rowIssue(editableTable(live(selected)!), preview: editing);
    }
    if (creation(selected) != null) return builderIssue(creation(selected)!);
    return rowIssue(editableTable(live(selected)!));
  }

  void requestTableDeletion(String id) {
    if (!mounted ||
        selected != id ||
        _view != _View.table ||
        live(id) == null ||
        stale ||
        saving ||
        deleting) {
      return;
    }
    stageTable(true);
  }

  Widget pendingDeletion() => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 3, 6, 3),
      decoration: BoxDecoration(
        color: danger.withValues(alpha: .08),
        border: Border.all(color: danger.withValues(alpha: .22)),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text('Deletion Pending', style: strong.copyWith(color: danger)),
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: panel(context),
              foregroundColor: danger,
              padding: const EdgeInsets.symmetric(horizontal: 18),
            ),
            onPressed: undoDraft,
            child: const Text('Undo'),
          ).responsive(),
        ],
      ),
    ),
  );

  Widget tableEditor() {
    final id = selected!, op = creation(id), stored = live(id);
    final t = stored == null ? null : editableTable(stored);
    final list = projected;
    final total = t == null
        ? 0
        : t.count +
              current.where((c) => c['kind'] == 'insert').length -
              current.where((c) => c['kind'] == 'delete').length;
    final titleNode = nameController(
      'title:$id',
      renaming ? editing!['value']['name'] : op?['table'] ?? title(id),
    );
    final creating = op != null;
    final locked = deleting || stale;
    final nameIssue = deleting || titleNode.text.isEmpty && !submitted
        ? null
        : tableIssue(titleNode.text, original: stored?.name);
    final headingText = creating ? 'Create Table' : 'Edit Table';
    final showColumns = creating || columns;
    final body = Builder(
      builder: (c) => ScrollNotificationObserver(
        child: NotificationListener<ScrollNotification>(
          onNotification: (event) =>
              trackSelection(event, OrbitFrame.clearance(c).bottom),
          child: SizedBox.expand(
            key: editorViewport,
            child: SingleChildScrollView(
              key: ValueKey((id, showColumns)),
              controller: showColumns ? _builderScroll : _rowScroll,
              padding:
                  OrbitFrame.clearance(c) +
                  const EdgeInsets.fromLTRB(16, 2, 16, 10),
              child: _EditorCards(
                page: showColumns ? 0 : pages[id] ?? 0,
                children: [
                  TextField(
                    selectAllOnFocus: false,
                    key: anchor(('title', id)),
                    controller: titleNode,
                    focusNode: _titleFocus,
                    readOnly:
                        locked || cellActive || (columnActive && !creating),
                    autocorrect: false,
                    enableSuggestions: false,
                    enableIMEPersonalizedLearning: false,
                    smartQuotesType: SmartQuotesType.disabled,
                    smartDashesType: SmartDashesType.disabled,
                    decoration:
                        editorDecoration(
                          context,
                          label: 'Table Name',
                          hint: 'e.g. Students',
                          error: nameIssue,
                        ).copyWith(
                          fillColor: tint(context),
                          suffixIconConstraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          suffixIcon: creating
                              ? null
                              : action(
                                  OrbitGlyph.trash,
                                  'Delete Table',
                                  locked ||
                                          saving ||
                                          sessionState.phase ==
                                              EditPhase.outcomeUnknown
                                      ? null
                                      : () => requestTableDeletion(id),
                                  color: danger,
                                ),
                        ),
                    textInputAction: TextInputAction.next,
                    onSubmitted: (_) {
                      if (creating) {
                        appendColumn();
                      } else if (settle()) {
                        _titleFocus.unfocus();
                      }
                    },
                    onChanged: (v) {
                      if (creating) {
                        typeName(op, null, v);
                        return;
                      }
                      if (!renaming) {
                        if (!settle()) return;
                        editTable();
                      }
                      if (renaming) {
                        _formName.value = titleNode.value;
                        editing!['value']['name'] = v;
                        error = null;
                        defer();
                        repaint();
                      }
                    },
                  ),
                  if (!creating) ...[
                    const SizedBox(height: 12),
                    OrbitPair(
                      first:
                          'Rows · ${t == null || t.count < 0 || total < 0 ? "–" : total}',
                      second: 'Columns · ${list.length}',
                      secondActive: columns,
                      onChanged: section,
                    ),
                  ],
                  sectionFeedback(),
                  OrbitExpansion(
                    child: deleting
                        ? pendingDeletion()
                        : const SizedBox(width: double.infinity),
                  ),
                  if (!deleting && showColumns) ...[
                    if (creating) label('Columns · ${list.length}'),
                    for (final (i, f) in list.indexed)
                      columnCard(f, i, list, locked),
                    if (!locked)
                      addCard(true, list.length < 32 ? appendColumn : null),
                  ] else if (!deleting && t != null)
                    ...recordCards(t, fields(id)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return screen(
      top(headingText, ''),
      LayoutBuilder(
        builder: (context, constraints) {
          // A keyboard can be reopened without changing focus. Respond to the
          // actual usable viewport, including split-screen and animated insets.
          final size = constraints.biggest;
          if (_editorSize != size) {
            _editorSize = size;
            if (cellActive && !showColumns) {
              later(() {
                final field = node.context;
                if (field != null &&
                    field.mounted &&
                    node.hasFocus &&
                    cellActive &&
                    _view == _View.table &&
                    !columns &&
                    selected == id) {
                  Scrollable.ensureVisible(field, alignment: .35);
                }
              });
            }
          }
          return body;
        },
      ),
      dock(),
    );
  }

  void appendRecord(Relation table) {
    if (saving || stale || columns || selected != table.name) return;
    if (columnActive || renaming) {
      if (!settle()) focusProblem();
      return;
    }
    if (cellActive && editing!['changed'] != true) {
      final rows = rowsOf(table);
      final i = rows.indexWhere((row) => row['rid'] == editing!['rid']);
      if (i >= 0 &&
          rows[i]['insert'] != null &&
          (rows[i]['insert']['patch'] as Map).isEmpty) {
        showAnchor((
          editing!['rid'],
          editing!['col'],
          i,
        ), focus: editing!['picker'] == true ? null : node);
        return;
      }
    }
    if (!settle() || rowIssue(table) != null) {
      focusProblem();
      return;
    }
    addRow(table);
  }

  Widget addCard(bool column, VoidCallback? onTap) {
    final text = column ? 'Add Column' : 'Add Row';
    final color = onTap == null ? subtle : accent;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Surface(
        Semantics(
          key: ValueKey(column ? 'add-column-card' : 'add-row-card'),
          button: true,
          enabled: onTap != null,
          label: text,
          onTap: onTap,
          excludeSemantics: true,
          child: OrbitInk(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 76),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 16,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OrbitIcon(OrbitGlyph.plus, color: color, size: 20),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(text, style: strong.copyWith(color: color)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget deletePill(String label, String description, VoidCallback? onDelete) =>
      Center(
        child: Semantics(
          label: description,
          button: true,
          enabled: onDelete != null,
          onTap: onDelete,
          excludeSemantics: true,
          child: TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: danger,
              backgroundColor: danger.withValues(alpha: .08),
              minimumSize: const Size(48, 40),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              tapTargetSize: MaterialTapTargetSize.padded,
              shape: const StadiumBorder(),
            ),
            icon: OrbitIcon(
              OrbitGlyph.trash,
              size: 18,
              color: onDelete == null ? subtle : danger,
            ),
            label: Text(label),
            onPressed: onDelete,
          ).responsive(),
        ),
      );

  Widget itemCard(String id, Key key, Widget child) {
    final entering = revealing == id && !still(context);
    return TweenAnimationBuilder<double>(
      key: key,
      duration: OrbitMotion.card(context),
      curve: OrbitMotion.ease,
      tween: Tween(begin: entering ? 0.0 : 1.0, end: 1.0),
      onEnd: () {
        if (revealing != id) return;
        revealing = null;
        if (mounted && _view == _View.table) {
          final focus = FocusManager.instance.primaryFocus?.context;
          if (focus != null &&
              focus.mounted &&
              (node.hasFocus || _builderFocus[id]?.hasFocus == true)) {
            Scrollable.ensureVisible(
              focus,
              alignment: .3,
              duration: OrbitMotion.selection(context),
              curve: OrbitMotion.ease,
            );
          }
        }
      },
      builder: (_, progress, card) => ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: progress,
          child: card,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Surface(
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 76),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget chevron(bool open) => AnimatedRotation(
    turns: open ? -.5 : 0,
    duration: OrbitMotion.card(context),
    curve: OrbitMotion.ease,
    child: const OrbitIcon(OrbitGlyph.down),
  );

  Widget columnCard(Json f, int i, List<Json> list, bool locked) {
    final String id = f['id'], name = f['name'];
    final op = creation(selected);
    final currentField = workingColumn?['id'] == id;
    final open = currentField && !columnFolded;
    final control = nameController('field:$selected:$id', name);
    final title = name.isEmpty ? 'column ${i + 1}' : name;
    final duplicate =
        name.isNotEmpty &&
        (currentField
                ? list.where((v) => v['id'] != id)
                : list.take(i).where((v) => v['id'] != workingColumn?['id']))
            .any(
              (v) =>
                  sqliteDesignKey(v['name'].trim()) ==
                  sqliteDesignKey(name.trim()),
            );
    final issue = duplicate
        ? 'Choose a different name'
        : name.isEmpty
        ? (submitted || currentField && columnFolded
              ? 'Name this column'
              : null)
        : nameIssue(name);
    final reason = list.length == 1
        ? 'Keep at least one column.'
        : (f['source'] == null ? null : barrier) ??
              (current
                      .where(isRowOp)
                      .any((o) => (o['patch'] as Map?)?.containsKey(id) == true)
                  ? 'Finish pending row edits before removing $title.'
                  : null);
    final details = fieldSummary(f);
    return itemCard(
      id,
      ValueKey(id),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              key: anchor(id),
              children: [
                Expanded(
                  child: TextField(
                    selectAllOnFocus: false,
                    controller: control,
                    focusNode: focusFor(id),
                    readOnly:
                        locked ||
                        (!currentField && editing != null && formIssue != null),
                    enableIMEPersonalizedLearning: false,
                    enableSuggestions: false,
                    autocorrect: false,
                    smartQuotesType: SmartQuotesType.disabled,
                    smartDashesType: SmartDashesType.disabled,
                    decoration: editorDecoration(
                      context,
                      hint: 'Column Name',
                      error: issue,
                    ).copyWith(fillColor: tint(context)),
                    textInputAction: TextInputAction.next,
                    onChanged: (v) {
                      if (currentField) {
                        changeColumn(() => f['name'] = v);
                      } else if (op != null) {
                        typeName(op, f, v);
                      } else {
                        if (!settle()) return;
                        editColumn(f);
                        if (workingColumn?['id'] == id) {
                          changeColumn(() => workingColumn!['name'] = v);
                        }
                      }
                    },
                    onSubmitted: (_) {
                      if (!settle()) return;
                      if (i + 1 < list.length) {
                        final next = list[i + 1]['id'];
                        showAnchor(next, focus: focusFor(next));
                      } else {
                        appendColumn();
                      }
                    },
                  ),
                ),
                IconButton(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  visualDensity: VisualDensity.standard,
                  icon: chevron(open),
                  tooltip: open ? 'Collapse $title' : 'Options For $title',
                  onPressed: locked || checkingKey
                      ? null
                      : () {
                          if (open) {
                            focusFor(id).unfocus();
                            linking = false;
                            if (columnIssue(f) == null) acceptColumn();
                            if (columnActive) {
                              repaint(() => columnFolded = true);
                              publish();
                            }
                            return;
                          }
                          if (currentField) {
                            repaint(() => columnFolded = false);
                            showAnchor(id);
                            return;
                          }
                          if (!settle()) {
                            focusProblem();
                            return;
                          }
                          FocusManager.instance.primaryFocus?.unfocus();
                          editColumn(
                            fields(selected!).firstWhere((v) => v['id'] == id),
                          );
                          showAnchor(id);
                        },
                ).responsive(),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 5, 4, 0),
              child: OrbitSwap(
                identity: details,
                child: Text(details, style: small),
              ),
            ),
            if (!open && currentField && issue == null)
              issueLine(columnIssue(f) ?? error)
            else if (!open && submitted && !compatible(f))
              issueLine('Save the referenced key first.'),
            OrbitExpansion(
              child: open
                  ? Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          columnPanel(),
                          protection('delete'),
                          deletePill(
                            'Delete Column',
                            'Delete Column $title',
                            locked || checkingKey
                                ? null
                                : reason != null
                                ? () => explainProtection('delete', reason)
                                : () {
                                    if (workingColumn?['id'] == id) {
                                      discardColumn(id);
                                    }
                                  },
                          ),
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}

/// Removing an item immediately detaches its controls, focus and semantics.
/// Only its empty space remains during the reflow, so a quick Undo can
/// safely reuse the original editor, anchor and selection.
class _EditorCards extends StatefulWidget {
  const _EditorCards({required this.children, required this.page});
  final List<Widget> children;
  final int page;

  @override
  State<_EditorCards> createState() => _EditorCardsState();
}

class _EditorCardsState extends State<_EditorCards> {
  final _leaving = <Key, int>{};

  @override
  void didUpdateWidget(_EditorCards oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.page != oldWidget.page) {
      _leaving.clear();
      return;
    }
    final present = widget.children.map((child) => child.key).toSet();
    _leaving.removeWhere((key, _) => present.contains(key));
    for (final (index, child) in oldWidget.children.indexed) {
      final key = child.key;
      if (key is ValueKey && !present.contains(key)) _leaving[key] = index;
    }
  }

  @override
  Widget build(BuildContext context) {
    final duration = OrbitMotion.card(context);
    final items = [...widget.children];
    if (duration == Duration.zero) _leaving.clear();
    for (final slot in _leaving.entries) {
      items.insert(
        slot.value.clamp(0, items.length),
        SizedBox(key: slot.key, height: 0),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in items)
          if (item.key is ValueKey && duration != Duration.zero)
            AnimatedSize(
              key: item.key,
              duration: duration,
              curve: OrbitMotion.ease,
              alignment: Alignment.topCenter,
              onEnd: () {
                if (mounted && _leaving.containsKey(item.key)) {
                  setState(() => _leaving.remove(item.key));
                }
              },
              child: item,
            )
          else
            item,
      ],
    );
  }
}
