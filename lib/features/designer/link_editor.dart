part of 'design.dart';

extension _LinkEditor on DesignerState {
  String? linkValidation(Json field) {
    if (barrier != null || compatible(field)) return null;
    final String? target = field['ref']?['table'];
    if (target != null && creation(target) != null) {
      return 'Save the referenced table and key first.';
    }
    return 'Choose a matching primary or unique key, or remove this link.';
  }

  Iterable<Relation> get parentTables => widget.tables.where(
    (table) =>
        table.name != selected &&
        !edits(table.name).any((op) => op['kind'] == 'drop'),
  );

  Iterable<Field> usableKeys(Relation parent, Json field) {
    final visible = fields(parent.name);
    return parent.fields.where(
      (key) =>
          key.unique &&
          sameAffinity(key.type, field['type']) &&
          visible.any((f) => f['source'] == key.name),
    );
  }

  String parentKeyName(Relation table, Field key) {
    final model = fields(
      table.name,
    ).where((f) => f['source'] == key.name).singleOrNull;
    return model?['name'] ?? key.name;
  }

  /// Choosing a table only browses its keys. A corresponding key choice
  /// or explicit removal is the sole undo step for this relationship.
  Future<void> pickEndpoint(Json field, {Relation? parent}) async {
    if (linkPicker != null ||
        !canInspect ||
        barrier != null ||
        field['composite'] == true ||
        !identical(field, workingColumn)) {
      return;
    }
    final origin = connectionContext;
    final signature = digest(field);
    final String? initial = linkTable ?? field['ref']?['table'];
    final String? selectedKey = field['ref']?['field'];
    final items = <OrbitChoice<String>>[
      if (parent == null)
        for (final table in parentTables)
          OrbitChoice(
            table.name,
            title(table.name),
            initial == table.name ? OrbitGlyph.check : OrbitGlyph.table,
          )
      else
        for (final key in usableKeys(parent, field))
          OrbitChoice(
            key.name,
            parentKeyName(parent, key),
            selectedKey != null &&
                    initial == field['ref']?['table'] &&
                    sqliteDesignKey(selectedKey) == sqliteDesignKey(key.name)
                ? OrbitGlyph.check
                : OrbitGlyph.key,
          ),
    ];
    if (items.isEmpty) return;
    repaint(() => linkPicker = parent == null ? 'Table' : 'Column');
    try {
      final result = await orbitMenu(
        context,
        items,
        title: parent == null
            ? 'Choose Table'
            : 'Choose Column In ${title(parent.name)}',
      );
      if (!mounted || result == null) return;
      if (!canInspect ||
          connectionContext != origin ||
          barrier != null ||
          !identical(field, workingColumn) ||
          signature != digest(field)) {
        connectionUnavailable();
        return;
      }
      final table = parentTables
          .where((t) => t.name == (parent?.name ?? result))
          .singleOrNull;
      if (table == null) {
        connectionUnavailable();
        return;
      }
      if (parent == null) {
        repaint(() => linkTable = table.name);
        return;
      }
      final key = usableKeys(
        table,
        field,
      ).where((k) => k.name == result).singleOrNull;
      if (key == null) {
        connectionUnavailable();
        return;
      }
      final existing = connectionFor(selected!, field['id']);
      if (existing?.target == table.name && existing?.key == key.name) return;
      changeColumn(() {
        linkTable = table.name;
        field['ref'] = <String, dynamic>{
          'table': table.name,
          'field': key.name,
        };
      });
    } finally {
      if (mounted) repaint(() => linkPicker = null);
    }
  }

  Widget endpoint(
    String caption,
    String value,
    OrbitGlyph icon,
    VoidCallback? tap,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      label(caption),
      Surface(
        radius: 15,
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          minTileHeight: 48,
          leading: OrbitIcon(icon, color: accent, size: 18),
          title: OrbitSwap(
            identity: value,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(value),
            ),
          ),
          trailing: tap == null ? null : chevron(linkPicker == caption),
          onTap: tap,
        ).responsive(),
      ),
    ],
  );

  Widget linkControls(Json field, String? limit, String? issue) {
    final Json? ref = field['ref'];
    final link = ref == null ? null : connectionFor(selected!, field['id']);
    final blocked = field['composite'] == true
        ? 'Keep all columns of this composite link together.'
        : limit;
    final locked = blocked != null || checkingKey || saving;
    final String? target = _referenceId(ids, linkTable ?? link?.target);
    final parent = target == null
        ? null
        : parentTables
              .where((t) => sqliteDesignKey(t.name) == sqliteDesignKey(target))
              .singleOrNull;
    final hasKeys = parent != null && usableKeys(parent, field).isNotEmpty;
    final matching = link != null && link.target == target;
    final tableName = target != null && ids.contains(target)
        ? title(target)
        : ref?['table'] as String?;
    final keyName = matching
        ? link.keyName
        : link == null && ref != null && linkTable == null
        ? ref['field'] as String?
        : null;
    final noChoice = parentTables.isEmpty
        ? 'Create another table with a primary or unique key first.'
        : parent != null && !hasKeys
        ? 'Choose a table with a matching primary or unique key.'
        : null;
    final summary = link == null
        ? ref == null
              ? 'No Link'
              : '${ref["table"]}.${ref["field"]}'
        : '${link.parentName}.${link.keyName}';
    return Column(
      key: anchor(('link', field['id'])),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          minTileHeight: 48,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          title: const Text('Link To Another Table', style: strong),
          subtitle: linking ? null : Text(summary, style: small),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (link != null)
                action(
                  OrbitGlyph.link,
                  'View Connection',
                  checkingKey || saving ? null : () => inspectConnection(link),
                ),
              chevron(linking),
            ],
          ),
          onTap: () => repaint(() {
            linking = !linking;
            linkTable = link?.target;
          }),
        ).responsive(),
        OrbitExpansion(
          child: !linking
              ? const SizedBox(width: double.infinity)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    endpoint(
                      'Table',
                      tableName ?? 'Choose Table',
                      OrbitGlyph.table,
                      locked || parentTables.isEmpty
                          ? null
                          : () => pickEndpoint(field),
                    ),
                    endpoint(
                      'Column',
                      keyName ?? 'Choose Column',
                      OrbitGlyph.key,
                      locked || !hasKeys
                          ? null
                          : () => pickEndpoint(field, parent: parent),
                    ),
                    issueLine(
                      blocked ??
                          issue ??
                          noChoice ??
                          (ref != null && !matching
                              ? 'Choose a key to replace $summary.'
                              : null),
                    ),
                    if (ref != null && blocked == null)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          style: TextButton.styleFrom(foregroundColor: danger),
                          onPressed: locked
                              ? null
                              : () {
                                  if (!identical(field, workingColumn) ||
                                      barrier != null ||
                                      field['composite'] == true ||
                                      !canInspect) {
                                    return;
                                  }
                                  changeColumn(() {
                                    field.remove('ref');
                                    linkTable = null;
                                  });
                                },
                          child: const Text('Remove Link'),
                        ).responsive(),
                      ),
                    if (ref == null && blocked == null)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          onPressed: locked || linkTable == null
                              ? null
                              : () => repaint(() => linkTable = null),
                          child: const Text('No Link'),
                        ).responsive(),
                      ),
                  ],
                ),
        ),
        if (!linking) issueLine(issue),
        protection('link'),
      ],
    );
  }
}
