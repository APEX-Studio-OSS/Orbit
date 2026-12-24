import 'dart:convert';
import 'draft_history.dart';
import 'design.dart';
import 'models.dart';

enum EditPhase {
  pristine,
  editing,
  validating,
  saving,
  saved,
  storageFailure,
  stale,
  outcomeUnknown,
}

class EditRejected extends Problem {
  final EditConflict conflict;
  final String? operation, kind, sqliteMessage;
  final int? revision;
  final List<String> columns;
  const EditRejected(
    super.message,
    this.conflict, [
    super.code,
    this.operation,
    this.revision,
    this.columns = const [],
    this.kind,
    this.sqliteMessage,
  ]);
}

/// The change may be durable. Only a fresh read can settle the receipt.
class EditUncertain extends Problem {
  final String request;
  const EditUncertain(this.request)
    : super(
        'Could not verify this change. Check the result before trying again.',
      );
}

enum EditCommand { save, discard, export, transfer }

typedef EditOwner = ({
  String chat,
  String database,
  int revision,
  String schema,
});
typedef SelectionId = ({String? table, String? row, String? field});
typedef EditRequest = ({
  EditOwner owner,
  SelectionId selection,
  int generation,
  String id,
  EditCommand command,
  String snapshot,
});
typedef EditReceipt = ({String request, String attempt, EditOwner owner});

enum RecoveryAction {
  changeValue,
  undoDelete,
  reload,
  checkResult,
  reviewRequired,
}

typedef EditConflict = ({
  SelectionId selection,
  RecoveryAction action,
  String reason,
});

/// All durable table intent belongs to one context. Focus, IME composition,
/// route and viewport are deliberately absent.
class EditSession {
  EditSession(this.owner, {this.generation = 0});
  final EditOwner owner;
  int generation;
  late DraftHistory<String> history;
  late Json base;
  final undo = <String, dynamic>{};
  List<Json> operations = [];
  Json? editing, blank;
  String? table;
  SelectionId get selection => (
    table: table,
    row: editing?['rid'] as String?,
    field: editing?['col'] as String?,
  );
  EditPhase phase = EditPhase.pristine;
  EditRequest? pending;
  EditReceipt? receipt;
  EditConflict? conflict;
  bool _closed = false;
  bool get stale =>
      phase == EditPhase.outcomeUnknown ||
      base['recoveryOnly'] == true ||
      base['chat'] != owner.chat ||
      base['pid'] != owner.database ||
      base['schema'] != owner.schema ||
      base['revision'] != owner.revision;
  List<Json> get staged => operations
      .where(
        (o) =>
            !blankTable(o) &&
            !(o['kind'] == 'insert' &&
                (o['patch'] as Map).isEmpty &&
                o['intent'] != true &&
                o['defaults'] != true),
      )
      .toList();
  Json? get draft => staged.isEmpty ? null : {...base, 'ops': staged};
  String snapshot() => jsonEncode({
    'ops': staged.where((o) => ownerOf(o) == table).toList(),
    'blank': blank?['id'] == table ? blank : null,
  });
  void invalidate() {
    generation++;
    pending = null;
    if (phase != EditPhase.outcomeUnknown) {
      phase = stale
          ? EditPhase.stale
          : editing != null || draft != null || undo.isNotEmpty
          ? EditPhase.editing
          : EditPhase.pristine;
    }
  }

  EditRequest? begin(EditCommand command) {
    if (_closed ||
        pending != null ||
        phase == EditPhase.outcomeUnknown ||
        stale && command != EditCommand.discard) {
      return null;
    }
    conflict = null;
    phase = EditPhase.validating;
    return pending = (
      owner: owner,
      selection: selection,
      generation: generation,
      id: uid(),
      command: command,
      snapshot: snapshot(),
    );
  }

  bool current(EditRequest request) =>
      !_closed &&
      pending == request &&
      selection == request.selection &&
      request.generation == generation &&
      request.snapshot == snapshot();
  bool committing(EditRequest request) {
    if (!current(request) || phase != EditPhase.validating) return false;
    phase = EditPhase.saving;
    return true;
  }

  bool finish(EditRequest request, EditPhase result, {String? attempt}) {
    if (!current(request)) return false;
    if (result == EditPhase.saved) {
      if (phase != EditPhase.saving ||
          attempt == null ||
          attempt != request.id) {
        return false;
      }
      receipt = (request: request.id, attempt: attempt, owner: owner);
    }
    phase = result;
    pending = null;
    return true;
  }

  void close() {
    _closed = true;
    invalidate();
  }
}

enum ResumeKind { sql, design, retained }

/// Issued from a specific stored revision of a conversation.
typedef ResumeTarget = ({
  ResumeKind kind,
  String chat,
  String database,
  String? table,
  String stamp,
});
