part of 'design.dart';

enum _ConnectionAction { edit, open }

/// Use the original SQLite identity or the draft's stable ID. Display names
/// can change while table and column IDs stay the same.
String? _referenceId(Iterable<String> ids, Object? reference) {
  if (reference is! String) return null;
  final key = sqliteDesignKey(reference);
  return ids.where((id) => sqliteDesignKey(id) == key).singleOrNull;
}

typedef _Connection = ({
  String source,
  String field,
  String target,
  String key,
  String tableName,
  String columnName,
  String parentName,
  String keyName,
  bool draft,
});

typedef _EditorOrigin = ({
  String table,
  String column,
  bool expanded,
  bool fromSql,
  List<Json> past,
  List<Json> future,
});

extension _Connections on DesignerState {
  bool proposedLink(String id, Json field) {
    final old = live(
      id,
    )?.fields.where((f) => f.name == field['source']).singleOrNull;
    final Json? ref = field['ref'];
    return old?.parent == null ||
        old?.reference == null ||
        ref == null ||
        sqliteDesignKey(old!.parent!) != sqliteDesignKey(ref['table']) ||
        sqliteDesignKey(old.reference!) != sqliteDesignKey(ref['field']);
  }

  _Connection? connectionFor(String source, String fieldId) {
    if (!ids.contains(source)) return null;
    final sourceFields = _view == _View.table && selected == source
        ? projected
        : fields(source);
    final field = sourceFields.where((f) => f['id'] == fieldId).singleOrNull;
    final Json? ref = field?['ref'];
    if (field == null || ref == null) return null;
    final target = _referenceId(ids, ref['table']);
    if (target == null) return null;
    final parent = target == source ? sourceFields : fields(target);
    final key = _referenceId(
      parent.map((f) => f['id'] as String),
      ref['field'],
    );
    if (key == null) return null;
    return (
      source: source,
      field: fieldId,
      target: target,
      key: key,
      tableName: title(source),
      columnName: field['name'] as String,
      parentName: title(target),
      keyName: parent.singleWhere((f) => f['id'] == key)['name'] as String,
      draft: proposedLink(source, field),
    );
  }

  // No selection, history binding, row load, camera or draft changes until
  // the owner explicitly chooses an action and both endpoints still match.
  Record get connectionContext => (
    widget.pid,
    widget.chat,
    widget.session,
    widget.revision,
    widget.schema,
    generation,
    selected,
    _view,
    base['token'],
  );

  bool get canInspect =>
      mounted &&
      !saving &&
      !stale &&
      !checkingKey &&
      (_view == _View.map || _view == _View.table) &&
      widget.saved['design'] != false &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      ModalRoute.isCurrentOf(context) == true;

  void connectionUnavailable() {
    if (!mounted) return;
    const reason = 'This connection changed. Reopen it in Design.';
    if (columnActive && columns) {
      repaint(() {
        protectedAction = 'link';
        protectedReason = reason;
      });
    } else {
      message(reason);
    }
  }

  Future<void> inspectConnection(_Connection link) async {
    if (inspecting || !mounted || activeOrbitSheet(context) != null) return;
    final origin = connectionContext;
    bool current() =>
        canInspect &&
        origin == connectionContext &&
        connectionFor(link.source, link.field) == link;
    if (!current()) {
      connectionUnavailable();
      return;
    }
    inspecting = true;
    try {
      final choice = await showOrbitSheet<_ConnectionAction>(
        context: context,
        builder: (c) => OrbitSheetFrame(
          title: 'Connection',
          header: _ConnectionHeading(link),
          body: orbitActions(c, [
            const OrbitChoice(
              _ConnectionAction.edit,
              'Edit Link',
              OrbitGlyph.edit,
            ),
            OrbitChoice(
              _ConnectionAction.open,
              'Open ${link.parentName}',
              OrbitGlyph.table,
            ),
          ]),
        ),
      );
      if (!mounted || choice == null) return;
      if (!current()) {
        connectionUnavailable();
        return;
      }
      if (choice == _ConnectionAction.edit) {
        revealConnection(link);
      } else if (_view == _View.map) {
        open(link.target, connection: true);
      } else if (selected != link.target) {
        // Never settle an unrelated, possibly incomplete field merely to navigate.
        if (hasFieldChange || editingName != null || !columnActive) {
          explainProtection(
            'link',
            'Finish the current edit before opening another table.',
          );
          return;
        }
        rememberOffset();
        connectionOrigins.add((
          table: link.source,
          column: link.field,
          expanded: linking,
          fromSql: fromComposer,
          past: [..._columnPast],
          future: [..._columnFuture],
        ));
        fromComposer = false;
        open(link.target, connection: true);
      }
    } finally {
      inspecting = false;
    }
  }

  void returnToConnection() {
    final origin = connectionOrigins.removeLast();
    if (stale || !ids.contains(origin.table)) {
      connectionOrigins.clear();
      _show(_View.map);
      connectionUnavailable();
      return;
    }
    fromComposer = origin.fromSql;
    open(origin.table, connection: true, linkField: origin.column);
    final field = fields(
      origin.table,
    ).where((f) => f['id'] == origin.column).singleOrNull;
    if (field == null || editing != null || deleting) {
      connectionUnavailable();
      return;
    }
    editColumn(field);
    _columnPast.addAll(origin.past);
    _columnFuture.addAll(origin.future);
    linking = origin.expanded;
    linkTable = field['ref']?['table'];
    _returning = true;
    restoreOffset();
  }

  void revealConnection(_Connection link) {
    if (edits(link.source).any((op) => op['kind'] == 'drop')) {
      message('Undo the pending table deletion to edit this link.');
      return;
    }
    if (_view == _View.map) {
      open(link.source, connection: true, linkField: link.field);
    }
    if (selected != link.source ||
        _view != _View.table ||
        editing != null && workingColumn?['id'] != link.field) {
      message('Finish the current edit before changing this link.');
      return;
    }
    final field = projected.where((v) => v['id'] == link.field).singleOrNull;
    if (field == null || connectionFor(link.source, link.field) != link) {
      connectionUnavailable();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    if (!columns) section(true);
    if (!columnActive) editColumn(field);
    if (workingColumn?['id'] != link.field) return;
    repaint(() {
      columnFolded = false;
      linkTable = link.target;
      linking = true;
      protectedAction = protectedReason = null;
    });
    showAnchor(('link', link.field));
    publish();
  }
}

class _ConnectionHeading extends StatelessWidget {
  const _ConnectionHeading(this.link);
  final _Connection link;

  @override
  Widget build(BuildContext context) {
    final source = '${link.tableName}.${link.columnName}';
    final parent = '${link.parentName}.${link.keyName}';
    final color = linkColor(context);
    return Semantics(
      label: '$source references $parent${link.draft ? ", Draft" : ""}',
      excludeSemantics: true,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '\u2068$source\u2069'),
                TextSpan(
                  text: '  →  ',
                  style: TextStyle(color: color),
                ),
                TextSpan(text: '\u2068$parent\u2069'),
              ],
            ),
            textDirection: TextDirection.ltr,
            style: heading,
          ),
          if (link.draft)
            DecoratedBox(
              decoration: ShapeDecoration(
                color: color.withValues(alpha: .1),
                shape: const StadiumBorder(),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 5,
                ),
                child: Text(
                  'Draft',
                  style: strong.copyWith(fontSize: 12, color: color),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
