import 'models.dart';

enum OrbitExit { busy, cancelled, stale, blocked }

// P is an existing immutable operation bound to the database ID, schema,
// originating session, draft revision, operation ID and original row identities.
// There is deliberately no default that can run an unknown operation.
sealed class OrbitDecision<P> {
  const OrbitDecision();
}

final class OrbitAllowed<P> extends OrbitDecision<P> {
  const OrbitAllowed(this.operation);
  final P operation;
}

final class OrbitDestructive<P> extends OrbitDecision<P> {
  const OrbitDestructive(this.operation, this.warning);
  final P operation;
  final OrbitWarning warning;
}

final class OrbitRefused<P> extends OrbitDecision<P> {
  const OrbitRefused(this.message);
  final String message;
}

final class OrbitWarning {
  const OrbitWarning({
    required this.title,
    required this.impact,
    required this.verb,
  });
  // Use real scoped information supplied by the worker.
  final String title;
  final String impact;
  final String verb;
}

sealed class OrbitOutcome<R> {
  const OrbitOutcome();
}

// The caller MUST inspect the real worker reply. Receipt-pending, partial
// metadata persistence, interruption and an uncertain commit are not success.
final class OrbitWorkerReply<R> extends OrbitOutcome<R> {
  const OrbitWorkerReply(this.reply);
  final R reply;
}

final class OrbitNoWrite<R> extends OrbitOutcome<R> {
  const OrbitNoWrite(this.reason, [this.message]);
  final OrbitExit reason;
  final String? message;
}

class OrbitDirectActions {
  bool _active = false;
  bool get busy => _active;

  // One instance shared by chat, keyboard submit, shortcuts and Design.
  // Capture an immutable request BEFORE calling. inspect must be read-only.
  // current checks owner lifetime, foreground state and exact revisions.
  // writeOnce rechecks all durable preconditions inside the worker's atomic
  // boundary. It must claim an operation ID once, reconcile receipts on
  // interruptions and never automatically retry. A thrown error must return
  // to the existing error/recovery path. Never retry in a catch block here.
  Future<OrbitOutcome<R>> submit<P extends Object, R>({
    required Future<OrbitDecision<P>> Function() inspect,
    required bool Function() current,
    required Future<bool> Function(OrbitWarning) confirmLoss,
    required Future<R> Function(P operation) writeOnce,
  }) async {
    if (_active) return OrbitNoWrite<R>(OrbitExit.busy);
    _active = true;
    try {
      if (!current()) return OrbitNoWrite<R>(OrbitExit.stale);
      final result = await inspect();
      if (!current()) return OrbitNoWrite<R>(OrbitExit.stale);

      final P operation;
      switch (result) {
        case OrbitRefused<P>(:final message):
          return OrbitNoWrite<R>(OrbitExit.blocked, message);
        case OrbitDestructive<P>(operation: final risky, :final warning):
          if (!await confirmLoss(warning)) {
            return OrbitNoWrite<R>(OrbitExit.cancelled);
          }
          operation = risky;
        case OrbitAllowed<P>(operation: final safe):
          operation = safe;
      }
      if (!current()) return OrbitNoWrite<R>(OrbitExit.stale);
      return OrbitWorkerReply<R>(await writeOnce(operation));
    } finally {
      // This releases only the tap guard. The persistent worker lock,
      // unresolved receipt and stale revision guards live independently.
      _active = false;
    }
  }
}

// The operation and its impact come from the guarded planner, never from
// matching words in a user's SQL or trusting a saved display label.
OrbitDecision<Review> decideWrite(Review plan, String database) {
  final visual = plan.plan.visual;
  final losses = List<String>.from(visual?['losses'] ?? const []);
  final target = '${plan.table} In $database';
  final count = amount(plan.affected, 'row');
  final dropTitle =
      'Delete “\u2068${plan.table}\u2069” From “\u2068$database\u2069”?';
  // Preserve the planner's exact loss list in the sealed operation. Only
  // condense a recognized, single-table impact, never an additional loss.
  if (plan.action == 'Drop' &&
      visual != null &&
      visual['count'] == 1 &&
      visual['subject'] == plan.table &&
      visual['step']?['kind'] == 'drop' &&
      visual['step']?['table'] == plan.table &&
      losses.length == 1 &&
      losses.single == 'Drop the table and all $count') {
    return OrbitDestructive(
      plan,
      OrbitWarning(
        title: dropTitle,
        impact: plan.affected < 0
            ? 'The row count is unavailable. This deletes all rows and can’t be undone.'
            : plan.affected == 0
            ? 'This can’t be undone.'
            : 'This also deletes $count. This can’t be undone.',
        verb: 'Delete Table',
      ),
    );
  }
  if (losses.isNotEmpty) {
    final drop = plan.action == 'Drop';
    return OrbitDestructive(
      plan,
      OrbitWarning(
        title: drop ? dropTitle : 'Save Changes To $target?',
        impact: '${losses.join(". ")}. This can’t be undone.',
        verb: drop ? 'Delete Table' : 'Save Changes',
      ),
    );
  }
  final String? verb = switch (plan.action) {
    'Drop' => 'Delete Table',
    'Delete from' when plan.affected > 0 => 'Delete $count',
    'Update' when plan.affected > 1 && !plan.plan.grouped => 'Update $count',
    _ => null,
  };
  if (verb == null) return OrbitAllowed(plan);
  return OrbitDestructive(
    plan,
    OrbitWarning(
      title: plan.action == 'Drop' ? dropTitle : '$verb In $target?',
      impact: plan.action == 'Drop'
          ? plan.affected <= 0
                ? 'The table and any rows will be removed permanently.'
                : 'The table and all $count will be removed permanently.'
          : 'This change cannot be undone.',
      verb: verb,
    ),
  );
}
