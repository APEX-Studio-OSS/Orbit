import 'models.dart';

/// The visible composer keeps the legacy shape so existing receipts can
/// identify it. An inactive text, selection and handoff always travel together.
const composerKeys = [
  'draft',
  'draftTarget',
  'draftName',
  'start',
  'end',
  'delivery',
  'deliveryScope',
];

void selectComposer(Json state, String target) {
  if (target.isEmpty) return;
  final String? old = state['draftTarget'];
  final parked = Json.from(state['parkedSql'] ?? {});
  if (old == target) return;
  final offsets = Json.from(state['feedOffsets'] ?? {});
  if (old != null && old.isNotEmpty && state['scroll'] is num) {
    offsets[old] = state['scroll'];
  }
  if (old != null) state['scroll'] = offsets.remove(target) ?? 0.0;
  if (offsets.isEmpty) {
    state.remove('feedOffsets');
  } else {
    state['feedOffsets'] = offsets;
  }
  if (old != null &&
      old.isNotEmpty &&
      (state['draft'] ?? '').toString().isNotEmpty) {
    parked[old] = <String, dynamic>{
      for (final key in composerKeys)
        if (state.containsKey(key)) key: state[key],
    };
  } else if ((old == null || old.isEmpty) &&
      (state['draft'] ?? '').toString().isNotEmpty &&
      !parked.containsKey(target)) {
    // Keep unbound text when the user picks a first database.
    state['draftTarget'] = target;
    return;
  }
  for (final key in composerKeys) {
    state.remove(key);
  }
  final Json? restored = parked.remove(target);
  if (restored != null) state.addAll(restored);
  state['draftTarget'] = target;
  if (parked.isEmpty) {
    state.remove('parkedSql');
  } else {
    state['parkedSql'] = parked;
  }
}
