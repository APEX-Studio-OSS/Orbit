part of 'workspace.dart';

extension _OrphanRecovery on _WorkspaceState {
  Future<void> recoverCopies() => safe(() async {
    if (!await prepareSwitch() || !mounted) return;
    final origin = generation;
    final WorkspaceStorage usage = await ask('storage');
    if (!mounted || generation != origin) return;
    if (usage.orphans.isEmpty) return;
    final result = await sheet<Json>(
      'Unavailable Databases',
      (_) => stack([
        for (final (index, item) in usage.orphans.indexed) ...[
          gap,
          Text(
            'Unavailable database ${index + 1} · ${item["attempts"]} history entries, ${item["drafts"]} drafts, ${item["kept"]} saved designs',
          ),
          for (final field in item['fields']) ...[
            Text('${field["label"]} · ${display(field["value"])}'),
            CopyControl(field['value'], label: 'Copy Value'),
          ],
          redButton(
            'Remove These Copies',
            usage.unresolved ? null : () => Navigator.pop(context, item),
          ),
        ],
        if (usage.unresolved)
          const Text(
            'Reopen the original database to check pending work before cleanup.',
          ),
      ]),
    );
    if (result == null || !mounted || generation != origin || !foreground) {
      return;
    }
    if (!await confirm(
      'Remove Private Copies?',
      'Delete all remaining history and unfinished work for this unavailable database, including Undo and Redo. Other databases and activity totals stay. This cannot be undone.',
      'Remove Copies',
      danger: true,
    )) {
      return;
    }
    if (!mounted ||
        generation != origin ||
        !foreground ||
        !await prepareSwitch() ||
        !mounted ||
        generation != origin) {
      return;
    }
    await removeCopies('removeOrphan', result['pid'], {
      'stamp': result['stamp'],
    });
  });

  Future<void> removeCopies(String op, String id, Json args) async {
    // Both callers have flushed the confirmed workspace. Do not let
    // a lifecycle save or a late editor callback republish that snapshot.
    if (!foreground ||
        switching ||
        editingChat ||
        loading ||
        busy ||
        applying ||
        changingMode ||
        saveFailed ||
        drafts.isNotEmpty ||
        debounce?.isActive == true) {
      throw staleChatScope;
    }
    final owner = chat, origin = generation, text = editor.text;
    editingChat = true;
    redraw(() => switching = true);
    try {
      focus.unfocus();
      final String? remaining = await widget.repo.call(op, id, {
        ...args,
        '_chat': owner,
      });
      if (!mounted || generation != origin || chat != owner) return;
      designHistories.removeWhere(
        (key, _) => key.split('/').elementAtOrNull(1) == id,
      );
      copyReload = (owner: remaining ?? uid(), text: text);
    } finally {
      editingChat = false;
      redraw(() => switching = false);
      if (mounted &&
          generation == origin &&
          chat == owner &&
          copyReload == null &&
          editor.text != text) {
        edited();
      }
    }
    final next = copyReload!.owner;
    await load(null, true, next, next == owner);
  }
}
