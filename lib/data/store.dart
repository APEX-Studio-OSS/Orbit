import 'dart:convert';
import 'dart:io';
import 'package:sqlite3/sqlite3.dart';
import '../domain/models.dart';
import '../domain/commands.dart';
import '../domain/composer.dart';

import '../engine/execution.dart';
import '../engine/native.dart';
import '../engine/policy.dart';
import '../engine/schema.dart';
import 'catalog.dart';
import 'reset.dart';

part 'management.dart';
part 'first_target.dart';
part 'directory.dart';

class Store extends Catalog {
  Store(super.root);

  String create(
    String name, {
    bool select = true,
    void Function(Database)? load,
    void Function(String)? published,
  }) {
    final n = projectName(name);
    unique(n);
    final reserved = proposal;
    final id = reserved ?? uid();
    // Reserve the final identity across retries, never the temporary filename.
    // Only an atomic publication job can point recovery to a staging file.
    final stage = reserved == null ? id : uid();
    final file = File('${path(stage)}.staging');
    file.createSync(exclusive: true);
    var verified = false;
    try {
      _populate(file, stage, id, n, select, load, reserved, published);
      verified = true;
    } finally {
      // A committed intent may already own the file if an acknowledgement
      // failed. Never discard such a file or a journal.
      if (!verified &&
          file.existsSync() &&
          cat.select('SELECT pid FROM file_job WHERE pid=?', [id]).isEmpty &&
          ![
            '-wal',
            '-shm',
            '-journal',
          ].any((suffix) => File('${file.path}$suffix').existsSync())) {
        file.deleteSync();
      }
    }
    finishFileJob(id);
    return id;
  }

  void _populate(
    File file,
    String stage,
    String id,
    String n,
    bool select,
    void Function(Database)? load,
    String? reserved,
    void Function(String)? published,
  ) {
    final db = sqlite3.open(file.path, mode: OpenMode.readWrite);

    try {
      configure(db);
      transaction(db, () {
        _initialize(db, id);
        load?.call(db);
        validate(db);
      });
    } finally {
      db.close();
    }
    // Publish only verified files. A failed import never replaces a project.
    if (File(path(id)).existsSync()) {
      throw const Problem('Identity conflict.');
    }
    transaction(cat, () {
      if (reserved != proposal) {
        throw const Problem('Database selection changed.');
      }
      cat.execute("INSERT INTO file_job VALUES(?,'publish',0)", [id]);
      unique(n);
      cat.execute(
        'INSERT INTO project(id,name,school,recent) VALUES(?,?,?,?)',
        [id, n, 0, DateTime.now().microsecondsSinceEpoch],
      );
      if (reserved != null) {
        prefer('staging:$id', stage);
        final layout = preference('firstLayout');
        if (layout != null) {
          cat.execute('UPDATE project SET state=? WHERE id=?', [layout, id]);
        }
        cat.execute(
          "DELETE FROM preference WHERE name IN ('firstTarget','firstLayout')",
        );
      }
      if (select || reserved != null) activate(id);
      published?.call(id);
    });
  }

  T withDb<T>(String pid, T Function(Database) use) {
    final db = open(pid);
    try {
      return use(db);
    } finally {
      db.close();
    }
  }

  // Keep only the identity change of an already accepted SQL statement in
  // the pending receipt. The layout follows it only if the write commits.
  Json? _layoutChange(Statement plan) {
    if (plan.kind != 'sql' || plan.link != null) return null;
    final policy = Policy(plan.sql);
    if (policy.verb == 'drop') return {'from': policy.table};
    if (policy.verb != 'alter') return null;
    final parts = tokens(plan.sql)
        .map((m) => m[0]!)
        .where((s) => !s.startsWith('--') && !s.startsWith('/*') && s != ';')
        .toList();
    if (parts.length != 6 ||
        parts[3].toLowerCase() != 'rename' ||
        parts[4].toLowerCase() != 'to') {
      return null;
    }
    final raw = parts.last;
    final next = raw.startsWith('"') || raw.startsWith('[')
        ? raw.substring(1, raw.length - 1)
        : raw;
    identifier(next);
    return {'from': policy.table, 'to': next};
  }

  Json home({String? select, String? previous, bool reopen = false}) {
    final pendingFiles = <String>{};
    for (final job in cat.select('SELECT pid FROM file_job')) {
      try {
        finishFileJob(job['pid']);
      } catch (_) {
        pendingFiles.add(job['pid']);
      }
    }
    final items = projects();
    final sharedPages = PageUsage.inspect(cat);
    final chat = chatId == null
        ? null
        : cat.select('SELECT * FROM chat WHERE id=?', [chatId]).firstOrNull;
    final String pid =
        select ??
        (reopen && chat != null ? chat['target'] : null) ??
        preference('active') ??
        proposal ??
        '';
    final p = items.where((x) => x['id'] == pid).firstOrNull;
    final Json draft = chat == null ? {} : readDraft(chat['state']);
    final proposed = pid == proposal;
    final Json layout = proposed
        ? jsonDecode(preference('firstLayout') ?? '{}')
        : p == null
        ? {}
        : jsonDecode(p['state']);
    if (chatId != null) splitDraft(layout, pid);
    if (select != null && (p == null || p['archived'] == 1)) {
      throw const Problem('Choose an available database.');
    }
    final state = <String, dynamic>{
      'project':
          p ??
          <String, dynamic>{
            if (pid.isNotEmpty) 'id': pid,
            'name': proposed
                ? 'Workspace'
                : pid.isEmpty
                ? 'Choose database'
                : 'Unavailable',
            if (proposed) 'proposed': true,
          },
      'nearLimit': sharedPages.nearLimit,
      'pendingFiles': pendingFiles.length,
      'companions': LocalReset(root)
          .files()
          .where(
            (f) =>
                !f.path.endsWith('.sqlite') && !f.path.endsWith('catalog.db'),
          )
          .length,
      'designs': [...retainedDesigns(pid), ...pendingDesigns(pid)],
      'projects': items,
      'prefs': <String, dynamic>{
        for (final row in cat.select(
          "SELECT * FROM preference WHERE name NOT LIKE 'copy:%' AND name NOT LIKE 'removed:%' AND name NOT LIKE 'closed:%' AND name NOT LIKE 'design:%' AND name NOT LIKE 'kept:%' AND name NOT LIKE 'sql:%' AND name NOT LIKE 'staging:%' AND name NOT LIKE 'creation:%' AND name NOT IN ('firstTarget','firstLayout','initials','setup')",
        ))
          row['name']: row['value'],
      },
      'state': <String, dynamic>{...layout, ...draft},
      'history': history(pid),
      'tables': <Relation>[],
    };
    if (pid.isEmpty) return state;
    if (proposed) {
      state['schema'] = _inspectTarget(pid, designSchema);
      state['revision'] = 0;
      selectComposer(state['state'], pid);
      return state;
    }
    try {
      if (p == null || p['archived'] == 1) {
        throw const Problem(
          'This database is archived or unavailable. Choose a database before running SQL.',
        );
      }
      if (pendingFiles.contains(pid)) throw const Problem(preservation);
      withDb(pid, (db) {
        recover(db, pid);
        if (select != null) validate(db);
        try {
          reconcileCopy(db, pid);
        } catch (_) {
          state['pendingFiles'] = pendingFiles.length + 1;
        }
        if (File('$root/$pid.checkpoint').existsSync()) {
          try {
            retireCheckpoint(db, pid);
          } catch (_) {
            state['pendingFiles'] = pendingFiles.length + 1;
          }
        }
        if (chatId != null) {
          final Json latest = jsonDecode(
            cat.select('SELECT state FROM project WHERE id=?', [
              pid,
            ]).single['state'],
          );
          splitDraft(latest, pid);
          state['state'] = <String, dynamic>{...latest, ...chatState(chatId!)};
        }
        state['schema'] = designSchema(db);
        state['history'] = history(pid);
        state['tables'] = schema(db);
        state['nearLimit'] =
            sharedPages.nearLimit || PageUsage.inspect(db).nearLimit;
        state['revision'] = revision(db, pid);
      });
      if (select != null || reopen) {
        selectComposer(state['state'], pid);
        transaction(cat, () {
          if (select != null && previous != null) {
            _recordSwitch(previous, pid, p['name']);
            state['history'] = history(pid);
            return;
          }
          activate(pid);
          if (chatId != null) {
            cat.execute('UPDATE chat SET target=? WHERE id=?', [pid, chatId]);
          }
        });
      }
    } catch (e) {
      if (select != null) rethrow;
      state['diagnostic'] = failure(e).message;
    }
    selectComposer(state['state'], pid);
    return state;
  }

  void state(String pid, Json data) {
    if (chatId != null) {
      saveWorkspace(pid, data);
      return;
    }
    cat.execute('UPDATE project SET state=? WHERE id=?', [
      jsonEncode(data),
      pid,
    ]);
    if (cat.updatedRows != 1) throw const Problem('Draft could not be saved.');
  }

  Review reviewDesign(
    String pid,
    Json draft,
    String subject,
    int stop, {
    String? attempt,
  }) {
    ensureTarget(pid);
    return _inspectTarget(pid, (db) {
      recover(db, pid);
      if (digest(chatState(chatId!)['canvases']?[pid]) != digest(draft)) {
        throw expired;
      }
      final copy = sqlite3.copyIntoMemory(db);
      try {
        configure(copy);
        return transaction(
          copy,
          () => visualReview(
            copy,
            pid,
            chatId,
            attempt ?? uid(),
            draft,
            subject,
            stop,
          ),
        );
      } finally {
        copy.close();
      }
    });
  }

  List<Statement> previewDesign(String pid, Json draft, int stop) {
    ensureTarget(pid);
    return _inspectTarget(pid, (db) {
      recover(db, pid);
      if (digest(chatState(chatId!)['canvases']?[pid]) != digest(draft)) {
        throw expired;
      }
      return planDesign(db, pid, chatId, draft, stop);
    });
  }

  Object submit(
    String pid,
    Statement plan, {
    int stop = 0,
    String? attempt,
    int? expectedRevision,
  }) {
    final id = attempt ?? uid();
    if (chatId != null) ensureTarget(pid);
    if (cat.select('SELECT 1 FROM attempt WHERE id=?', [id]).isNotEmpty) {
      throw const Problem('Already submitted. Check history.');
    }
    return _inspectTarget(pid, (db) {
      recover(db, pid);
      if (expectedRevision != null && expectedRevision != revision(db, pid)) {
        throw expired;
      }
      checkDelivery(pid, plan);
      try {
        if (!plan.grouped &&
            plan.kind == 'sql' &&
            plan.bindings.single.isEmpty) {
          final cmd = CatalogCommand.parse(plan.sql);
          if (cmd != null) return command(pid, plan.sql, id, cmd, db);
        }
        if (!plan.grouped && plan.link == null && Policy(plan.sql).read) {
          final a = Attempt(id, plan.source, result: read(db, plan, stop));
          record(pid, a);
          return a;
        }
        final copy = sqlite3.copyIntoMemory(db);
        try {
          configure(copy);
          return transaction(
            copy,
            () => change(copy, pid, id, plan, stop, chatId),
          );
        } finally {
          copy.close();
        }
      } catch (e) {
        final err = failure(e);
        if (err.code == 9 ||
            err.code == 5 ||
            err.code == 13 ||
            err.code == 776) {
          throw err;
        }
        record(
          pid,
          Attempt(
            id,
            plan.source,
            kind: plan.kind,
            error: e is SqliteException ? e.message : err.message,
            errorCode: err.code,
          ),
        );
        throw err;
      }
    });
  }

  void checkpoint(Database db, String pid) {
    final path = '$root/$pid.checkpoint';
    if (File(path).existsSync()) {
      retireCheckpoint(db, pid);
      if (File(path).existsSync()) {
        throw const Problem('Check the earlier recovery copy first.');
      }
    }
    reconcileCopy(db, pid);
    final token = uid();
    final temp = File('$path.$token.tmp');
    cat.execute('INSERT INTO preference VALUES (?,?)', [
      'copy:$pid',
      jsonEncode({'token': token, 'revision': revision(db, pid)}),
    ]);
    try {
      checkpointInto(db, temp.path);
      final copy = sqlite3.open(temp.path, mode: OpenMode.readOnly);
      try {
        configure(copy, writable: false);
        if (revision(copy, pid) != revision(db, pid)) {
          throw const Problem(preservation);
        }
        validate(copy);
      } finally {
        copy.close();
      }
      onFileBoundary?.call('copy');
      temp.renameSync(path);
      onFileBoundary?.call('checkpoint');
    } finally {
      if (temp.existsSync() &&
          !const [
            '-journal',
            '-wal',
            '-shm',
          ].any((s) => File('${temp.path}$s').existsSync())) {
        temp.deleteSync();
      }
      if (!temp.existsSync()) {
        cat.execute('DELETE FROM preference WHERE name=?', ['copy:$pid']);
      }
    }
  }

  Attempt apply(
    Review approval, {
    bool direct = false,
    bool requireComposer = false,
    String? turn,
    void Function()? afterPending,
    void Function()? beforeCommit,
    void Function()? afterCommit,
  }) {
    final pid = approval.project;
    if (approval.chat != chatId) {
      throw const Problem('Chat changed. Reopen the draft.');
    }
    if (chatId != null) ensureTarget(pid);
    if (requireComposer) expectRun(pid, approval.plan.source, turn);
    if (proposal == pid) {
      if (approval.revision != 0 || approval.action != 'Create') throw expired;
      checkDelivery(pid, approval.plan, direct: direct);
      create(
        'Workspace',
        published: (created) {
          if (created != pid) throw expired;
          if (chatId != null) ensureTarget(pid);
          if (requireComposer) expectRun(pid, approval.plan.source, turn);
          checkDelivery(pid, approval.plan, direct: direct);
        },
      );
    }
    if (preference('active') != pid) {
      throw const Problem('Database changed. Reopen the draft.');
    }
    return withDb(pid, (db) {
      recover(db, pid);
      if (revision(db, pid) != approval.revision) {
        throw const Problem('The data changed. Reopen the draft.');
      }
      if (direct && !approval.plan.grouped) throw expired;
      if (approval.plan.visual?['schemaChange'] == true ||
          ['Link', 'Alter', 'Drop'].contains(approval.action)) {
        checkpoint(db, pid);
      }
      final attempt = Attempt(
        approval.id,
        approval.plan.source,
        kind: approval.plan.kind,
        summary: approval.completed(preferenceName(pid)),
      );
      var recorded = false, wrote = false;
      try {
        transaction(db, () {
          if (revision(db, pid) != approval.revision) {
            throw const Problem('Revision conflict.');
          }
          if (preference('active') != pid ||
              cat.select(
                'SELECT id FROM attempt WHERE pid=? AND pending IS NOT NULL',
                [pid],
              ).isNotEmpty) {
            throw const Problem('Database changed. Reopen before continuing.');
          }
          transaction(cat, () {
            if (chatId != null) ensureTarget(pid);
            if (requireComposer) expectRun(pid, approval.plan.source, turn);
            checkDelivery(pid, approval.plan, direct: direct);
            record(
              pid,
              attempt,
              pending: approval.signature,
              baseRevision: approval.revision,
            );
            if (approval.plan.design == null && chatId != null) {
              trackRun(
                approval.id,
                pid,
                approval.plan.source,
                layoutChange: _layoutChange(approval.plan),
              );
            }
            if (approval.plan.design != null) {
              final Json seal = jsonDecode(approval.plan.design!);
              prefer(
                'design:${approval.id}',
                jsonEncode({
                  'next': seal['next'],
                  'step': seal['step'],
                  'token': seal['draft']['token'],
                  'direct': direct,
                  'source': approval.plan.source,
                  'delivery': digest(approval.plan.design),
                }),
              );
            }
          });
          recorded = true;
          afterPending?.call();
          final actual = change(db, pid, approval.id, approval.plan, 0, chatId);
          if (actual.signature != approval.signature) {
            throw const Problem('The target rows changed. Reopen the draft.');
          }
          db.execute('UPDATE _orbit_identity SET rev=rev+1 WHERE id=?', [pid]);
          db.execute('INSERT INTO _orbit_receipts VALUES(?,?,?)', [
            approval.id,
            approval.revision + 1,
            actual.signature,
          ]);
          wrote = true;
          beforeCommit?.call();
        });
      } catch (_) {
        // A pre-commit rejection is known to have rolled back. A failed COMMIT
        // may be ambiguous, so retain the pending attempt for receipt recovery.
        if (recorded && !wrote && db.autocommit) {
          transaction(cat, () {
            settleDesign(approval.id, pid, false);
            cat.execute(
              'DELETE FROM attempt WHERE id=? AND pending IS NOT NULL',
              [approval.id],
            );
          });
        }
        rethrow;
      }
      afterCommit?.call();
      recover(db, pid);
      retireCheckpoint(db, pid);
      return attempt;
    });
  }
}
