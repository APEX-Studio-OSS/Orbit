import 'dart:collection';
import 'models.dart';

/// The session and schema must still match when an asynchronous result lands.
/// Bump generation on every switch, invalidation and return from background.
typedef DesignContext = ({
  String databaseId,
  String chatId,
  String draftId,
  String schemaDigest,
  int databaseRevision,
  int generation,
});

typedef DesignTicket = ({DesignContext context, int edit});

/// Keep one instance per design draft. T must be an immutable, sparse edit set.
/// Store deltas, never materialized rows from an entire table. History belongs
/// to the UI, while commit receipts and draft recovery belong to the repository.
class DraftHistory<T extends Object> {
  DraftHistory(this._context, T initial, {this.capacity = 40})
    : _value = initial,
      _saved = initial {
    if (capacity < 1) throw ArgumentError.value(capacity, 'capacity');
  }

  final int capacity;
  final _past = ListQueue<T>();
  final _future = ListQueue<T>();
  DesignContext _context;
  T _value;
  T _saved;
  int _edit = 0;
  DesignTicket? _inFlight;
  DesignTicket? _ready;

  T get value => _value;
  Iterable<T> get past => _past;
  Iterable<T> get future => _future;
  void restore(Iterable<T> past, Iterable<T> future) {
    _past
      ..clear()
      ..addAll(past);
    _future
      ..clear()
      ..addAll(future);
    _invalidate();
  }

  bool get dirty => _value != _saved;
  bool get canUndo => _past.isNotEmpty;
  bool get canRedo => _future.isNotEmpty;
  bool get planning => _inFlight != null;
  DesignTicket get ticket => (context: _context, edit: _edit);
  bool current(DesignTicket tag) => tag == ticket;
  bool canSend(DesignTicket tag) => _ready == tag && current(tag);

  void _invalidate() {
    _edit++;
    _ready = null;
    _inFlight = null;
  }

  /// Commit one logical edit per field or completed drag. During IME
  /// composition keep the transient editor value outside the undo stack.
  void change(T next) {
    if (_value == next) return;
    _past.addLast(_value);
    if (_past.length > capacity) _past.removeFirst();
    _future.clear();
    _value = next;
    _invalidate();
  }

  void undo() {
    if (!canUndo) return;
    _future.addLast(_value);
    _value = _past.removeLast();
    _invalidate();
  }

  void redo() {
    if (!canRedo) return;
    _past.addLast(_value);
    _value = _future.removeLast();
    _invalidate();
  }

  /// A detached Design keeps its undo stack, but no preview or approval
  /// follows it to its new workspace.
  void detach(String owner) {
    _invalidate();
    _context = (
      databaseId: _context.databaseId,
      chatId: owner,
      draftId: _context.draftId,
      schemaDigest: _context.schemaDigest,
      databaseRevision: _context.databaseRevision,
      generation: _context.generation + 1,
    );
  }

  /// Call before dismissing or changing identity. Do not transplant the old
  /// draft to another database. Start a separate history for the new target.
  void invalidatePreview() => _invalidate();

  /// Use after a successful conflict resolution for this exact draft.
  void rebase(DesignContext context, T resolved) {
    if (context.databaseId != _context.databaseId ||
        context.draftId != _context.draftId ||
        context.chatId != _context.chatId) {
      throw StateError('Use a new draft for a different target.');
    }
    _context = context;
    _past.clear();
    _future.clear();
    _value = resolved;
    _invalidate();
  }

  /// A draft write completing is not a database mutation. The persistence
  /// layer must also serialize writes and reject late revisions durably.
  bool acknowledgeDraft(DesignTicket tag) {
    if (!current(tag)) return false;
    _saved = _value;
    return true;
  }

  /// Begin SQL generation once. Return null when the same tap is in flight.
  DesignTicket? beginPreview() {
    if (_inFlight != null) return null;
    _invalidate();
    return _inFlight = ticket;
  }

  /// A stale response cannot cancel a newer pending generation.
  bool finishPreview(DesignTicket tag, {required bool succeeded}) {
    if (_inFlight != tag || !current(tag)) return false;
    _inFlight = null;
    _ready = succeeded ? tag : null;
    return succeeded;
  }

  /// Consume only when the composer handoff is durably accepted. The runner
  /// must independently verify target, live revision and approval before write.
  bool consume(DesignTicket tag) {
    if (!canSend(tag)) return false;
    _invalidate();
    return true;
  }
}

/// Persist only changed spans of the sparse operation list, never grid rows.
/// Reading either stack starts at the exact current table snapshot.
extension DurableUndo on DraftHistory<String> {
  Json encodeHistory() {
    List<List<Object>> deltas(Iterable<String> entries) {
      var from = value;
      final result = <List<Object>>[];
      for (final to in entries.toList().reversed) {
        var start = 0, end = 0;
        while (start < from.length &&
            start < to.length &&
            from[start] == to[start]) {
          start++;
        }
        while (end < from.length - start &&
            end < to.length - start &&
            from[from.length - end - 1] == to[to.length - end - 1]) {
          end++;
        }
        result.add([start, end, to.substring(start, to.length - end)]);
        from = to;
      }
      return result;
    }

    return {'past': deltas(past), 'future': deltas(future)};
  }

  void decodeHistory(Json state) {
    Iterable<String> expand(List entries) {
      var from = value;
      final result = <String>[];
      for (final List delta in entries) {
        from =
            from.substring(0, delta[0]) +
            (delta[2] as String) +
            from.substring(from.length - (delta[1] as int));
        result.add(from);
      }
      return result.reversed;
    }

    restore(expand(state['past']), expand(state['future']));
  }
}
