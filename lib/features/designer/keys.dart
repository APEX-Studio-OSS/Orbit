part of 'design.dart';

extension _Keys on DesignerState {
  Future<void> chooseKey() async {
    finish();
    candidates = null;
    _show(_View.key);
    final t = live(selected);
    if (t == null) return;
    final token = ++request;
    try {
      final rows = await widget.ask('keys', {...identity, 'table': t.name});
      if (mounted && request == token) {
        repaint(() => candidates = entriesOf(rows));
      }
    } catch (e) {
      if (mounted && request == token) message('$e');
    }
  }

  Widget keyPage() {
    final t = live(selected);
    final list = fields(selected!);
    return screen(
      top('Choose Column', title(selected!), database: false),
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          note(
            t == null
                ? 'Make one column the primary key. Its name and type stay the same.'
                : 'Make an existing column Required and Unique. Each of the ${amount(t.count, "row")} must have a different value.',
          ),
          if (error != null)
            note(
              error!,
              bad: true,
              actions: TextButton(
                onPressed: chooseKey,
                child: const Text('Try Again'),
              ).responsive(),
            )
          else if (t != null && candidates == null)
            const LinearProgressIndicator()
          else
            block([
              for (final c in list.where((c) => c['name'].trim().isNotEmpty))
                Builder(
                  builder: (context) {
                    final choice = candidates
                        ?.where((v) => v['field'] == c['source'])
                        .firstOrNull;
                    final String? reason = t == null
                        ? null
                        : choice == null
                        ? 'Save this column first'
                        : choice['reason'];
                    return ListTile(
                      enabled: reason == null,
                      title: Text(c['name']),
                      subtitle: Text(reason ?? c['type']),
                      trailing: reason == null
                          ? const OrbitIcon(OrbitGlyph.forward)
                          : null,
                      onTap: reason != null
                          ? null
                          : () {
                              if (t == null) {
                                c['primary'] = true;
                              } else {
                                c['unique'] = true;
                                c['required'] = true;
                              }
                              stageFields(list);
                            },
                    ).responsive();
                  },
                ),
            ]),
        ],
      ),
      const SizedBox.shrink(),
    );
  }
}
