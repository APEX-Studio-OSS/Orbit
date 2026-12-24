import 'dart:ffi';
import 'dart:isolate';
import 'package:ffi/ffi.dart';
import '../data/catalog.dart';
import '../data/store.dart';
import '../domain/table_blueprint.dart';
import '../domain/models.dart';
import 'execution.dart';

class Job {
  final String root, op, pid;
  final Json args;
  final int flag;
  const Job(this.root, this.op, this.pid, this.args, this.flag);
  Future<dynamic> launch() => Isolate.run(run);

  // A blank chat has no row until its first draft. Only a closed marker
  // retires its ID. Home will read the surviving row and its current target.
  String? _writableChat(Store store) {
    final owner = store.chatId;
    if (owner == null || store.preference('closed:${digest(owner)}') != null) {
      return null;
    }
    return owner;
  }

  dynamic run() {
    Store? opened;
    try {
      final store = opened = Store(root);
      final data = Json.from(args);
      store.chatId = data.remove('_chat');
      switch (op) {
        case 'home':
          return store.home(
            select: data['select'],
            previous: data['select'] == null ? null : pid,
            reopen: data['reopen'] ?? false,
          );
        case 'create':
          return store.create(data['name'], select: false);
        case 'switch':
          store.switchTo(pid, data['id']);
          return;
        case 'projectList':
          return store.projects();
        case 'directory':
          return store.directory(
            includeTables: data['includeTables'] ?? true,
            cache: data['cache'] ?? const <String, dynamic>{},
          );
        case 'chatScope':
          return store.chatScope(data['id']);
        case 'renameChat':
          return store.renameChat(data['id'], data['stamp'], data['title']);
        case 'deleteChat':
          return store.deleteChat(
            data['id'],
            data['stamp'],
            retain: data['retain'] != false,
          );
        case 'resumeDesign':
          if (data['target'] != null) {
            final target = data['target'];
            if (target.database != pid || target.chat != data['id']) {
              throw staleChatScope;
            }
            store.resumeOwned(target);
          } else {
            store.resumeDesign(pid, data['id']);
          }
          return;
        case 'recent':
          return store.recent(
            search: data['query'] ?? '',
            after: data['after'],
            cancelled: () =>
                flag != 0 && Pointer<Uint8>.fromAddress(flag).value != 0,
            offset: data['offset'] ?? 0,
          );
        case 'createReviewed':
          if (data.containsKey('turn')) {
            store.expectRun(pid, data['sql'], data['turn']);
          }
          return store.createReviewed(
            pid,
            data['sql'],
            data['attempt'],
            fromComposer: data.containsKey('turn'),
            turn: data['turn'],
          );
        case 'hasUnavailableCopies':
          return store.orphanCopies().isNotEmpty;
        case 'storage':
          return store.inventory();
        case 'copies':
          return store.privateScope(pid);
        case 'removeOrphan':
          store.removeOrphan(pid, data['stamp']);
          return _writableChat(store);
        case 'manage':
          if (data['expected'] != null &&
              store.cat.select(
                'SELECT id FROM project WHERE id=? AND name=? COLLATE BINARY AND archived=?',
                [pid, data['expected'], data['archived']],
              ).isEmpty) {
            throw const Problem(
              'This database changed. Reopen its management options.',
            );
          }
          store.manage(pid, data['action'], data['name']);
          if (data['action'] == 'deleteAll') return _writableChat(store);
          return;
        case 'submit':
          if (data.containsKey('turn')) {
            store.expectRun(
              pid,
              (data['plan'] as Statement).source,
              data['turn'],
            );
          }
          return store.submit(
            pid,
            data['plan'],
            stop: flag,
            attempt: data['attempt'],
            expectedRevision: data['revision'],
          );
        case 'apply':
          return store.apply(
            data['review'],
            direct: data['direct'] == true,
            requireComposer: data['requireComposer'] == true,
            turn: data['turn'],
          );
        case 'reviewDesign':
          return store.reviewDesign(
            pid,
            data['draft'],
            data['subject'],
            flag,
            attempt: data['attempt'],
          );
        case 'keys':
          store.ensureTarget(pid);
          return store.withDb(pid, (db) => keyCandidates(db, pid, data, flag));
        case 'example':
          store.ensureTarget(pid);
          return store.withDb(pid, (db) => conversionExample(db, pid, data));
        case 'parentPage':
          store.ensureTarget(pid);
          return store.withDb(pid, (db) => designPage(db, pid, data, flag));
        case 'designPage':
          store.ensureTarget(pid);
          return store.withDb(pid, (db) => designPage(db, pid, data));
        case 'preview':
          return store.previewDesign(pid, data['draft'], flag);
        case 'state':
          store.state(pid, data);
          return;
        case 'history':
          return store.history(
            pid,
            search: data['query'] ?? '',
            saved: data['saved'] ?? false,
            offset: data['offset'] ?? 0,
          );
        case 'profile':
          transaction(store.cat, () {
            for (final key in ['name', 'avatar']) {
              if (data.containsKey(key)) store.prefer(key, data[key]);
            }
          });
          return;
        case 'prefer':
          store.prefer(data['key'], data['value']);
          return;
        case 'activity':
          return store.activity();
        case 'read':
          return store.withDb(pid, (db) => read(db, data['plan'], flag));
        default:
          throw StateError('Unknown request');
      }
    } on DesignIssue catch (e) {
      throw Problem(e.message);
    } catch (e) {
      throw failure(e);
    } finally {
      opened?.close();
    }
  }
}

/// A job owns its own connection. The UI never handles a SQLite pointer.
class Repository {
  final String root;
  Pointer<Uint8>? _flag, _search, _choices;
  void cancelSearch() {
    _search?.value = 1;
  }

  Repository(this.root);
  int _running = 0;
  bool _editing = false, _submitting = false;
  // All in-process callers use this repository. Restarts have no queued
  // callbacks and obtain chat IDs exclusively from surviving catalog rows.
  final _retired = <String>{};
  Future<dynamic> call(String op, String pid, [Json data = const {}]) async {
    final exclusive = const {
      'removeOrphan',
      'renameChat',
      'deleteChat',
      'resumeDesign',
    }.contains(op);
    final submission =
        op == 'home' && data['select'] != null ||
        const {
          'create',
          'createReviewed',
          'apply',
          'submit',
          'manage',
          'switch',
        }.contains(op);
    if (_retired.contains(data['_chat'])) {
      throw const Problem('This chat has closed.');
    }
    if (_editing || exclusive && _running != 0 || submission && _submitting) {
      throw const Problem('Finish the current operation first.');
    }
    if (exclusive) _editing = true;
    if (submission) _submitting = true;
    _running++;
    final cancellable =
        op == 'submit' ||
        op == 'preview' ||
        op == 'reviewDesign' ||
        op == 'keys';
    final searching = op == 'recent', choosing = op == 'parentPage';
    if (choosing) _choices?.value = 1;
    if (searching) cancelSearch();
    final byte = cancellable || searching || choosing ? calloc<Uint8>() : null;
    if (choosing) {
      _choices = byte;
    } else if (searching) {
      _search = byte;
    } else if (byte != null) {
      _flag = byte;
    }
    try {
      final result = await Job(
        root,
        op,
        pid,
        data,
        byte?.address ?? 0,
      ).launch();
      if (op == 'deleteChat') _retired.add(data['id']);
      return result;
    } finally {
      _running--;
      if (exclusive) _editing = false;
      if (submission) _submitting = false;
      if (byte != null) {
        if (_choices == byte) _choices = null;
        if (_search == byte) _search = null;
        if (_flag == byte) _flag = null;
        calloc.free(byte);
      }
    }
  }

  void stop() {
    _flag?.value = 1;
    _choices?.value = 1;
    cancelSearch();
  }
}
