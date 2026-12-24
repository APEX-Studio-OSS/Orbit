part of 'catalog.dart';

/// A delta is relative to its exact base. Decode before mapping, then
/// recompress against the new base before the receipt becomes visible.
void rebaseSession(Json session, Json before, Json next, Json step) {
  final subject = ownerOf(step);
  final changes = operations(
    before,
  ).where((op) => ownerOf(op) == subject && !isRowOp(op)).toList();
  if (changes.isEmpty) return;
  changes.sort((a, b) => _order(a).compareTo(_order(b)));
  void map(List<Json> operations) {
    for (final op in changes) {
      mapReferences(op, operations);
    }
  }

  final Json histories = session['undo'] ?? <String, dynamic>{};
  for (final entry in histories.entries) {
    if (entry.key == subject || entry.value is! Map) continue;
    final Json stack = entry.value;
    final key = entry.key;
    String snapshot(Json draft) => jsonEncode({
      'ops': operations(draft).where((op) => ownerOf(op) == key).toList(),
      'blank': session['blank']?['id'] == key ? session['blank'] : null,
    });
    final base = snapshot(before);
    if (stack['snapshot'] != digest(base)) {
      throw const Problem(
        'Saved history differs from the draft. Review it before changing a linked table.',
      );
    }
    String mapped(String raw) {
      final Json data = jsonDecode(raw);
      final edits = operations(data);
      if (edits.any((op) => ownerOf(op) != key)) throw expired;
      map([...edits, if (data['blank'] != null) data['blank'] as Json]);
      return jsonEncode(data);
    }

    final history = DraftHistory<String>(
      (
        databaseId: before['pid'] as String,
        chatId: before['chat'] as String,
        draftId: key,
        schemaDigest: before['schema'] as String,
        databaseRevision: before['revision'] as int,
        generation: 0,
      ),
      base,
      capacity: 32,
    )..decodeHistory(stack);
    final current = mapped(base);
    final updated = DraftHistory<String>(
      history.ticket.context,
      current,
      capacity: 32,
    )..restore(history.past.map(mapped), history.future.map(mapped));
    stack.addAll({'snapshot': digest(current), ...updated.encodeHistory()});
  }
  final Json? active = session['editing'];
  map([
    if (session['blank'] != null) session['blank'] as Json,
    if (active?['value'] is Map) active!['value'] as Json,
  ]);
  if (active != null &&
      active['schema'] == before['schema'] &&
      active['revision'] == before['revision'] &&
      session['table'] != subject) {
    active['revision'] = next['revision'];
    active['schema'] = next['schema'];
  }
}

int _order(Json op) => op['kind'] == 'rename' && op['field'] == null ? 1 : 0;
