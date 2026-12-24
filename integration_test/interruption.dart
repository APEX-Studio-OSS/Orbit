import '../test/support/school.dart';
// Debug-only entrypoint for real Android process death. The release entrypoint
// never imports this file or reads any of its test markers.
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/material.dart';

import 'package:orbit/app/workspace.dart' show documents;
import 'package:orbit/data/store.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/engine/execution.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(
      home: Scaffold(body: Center(child: Text('Orbit · Interruption check'))),
    ),
  );
  final root = await documents.invokeMethod<String>('root');
  final seed = androidSeed();
  await Isolate.run(() => probe(root!, seed));
}

void probe(String root, String seed) {
  final marker = File('$root/orbit-probe');
  final last = marker.existsSync() ? marker.readAsStringSync() : 'start';
  void signal(String message) => marker.writeAsStringSync(message, flush: true);
  void pause(String label) {
    signal(label);
    sleep(const Duration(minutes: 2));
    throw StateError('Force-stop was not received');
  }

  void check(bool ok) {
    if (!ok) throw StateError('Interrupted data mismatch');
  }

  try {
    const draftPhases = [
      'settled',
      'draftBefore',
      'draftDuring',
      'draftAfter',
      'draftAgain',
      'full',
    ];
    if (draftPhases.contains(last)) {
      final state = Store('$root/discard-probe');
      final pid = last == 'settled'
          ? state.create('Lessons')
          : state.projects().single['id'] as String;
      state.chatId = 'lesson';
      const sql = {
        'draft': 'unrelated',
        'held': ['kept'],
      };
      if (last == 'settled') {
        final again = Store('$root/files-4');
        check(again.home()['pendingFiles'] == 0 && again.projects().isEmpty);
        again.close();
        state.state(pid, {
          ...sql,
          'canvases': {
            pid: {
              'ops': [
                {'kind': 'create', 'id': uid(), 'name': 'Unfinished'},
              ],
            },
          },
        });
        pause('draftBefore');
      }
      final record = state.chatState('lesson');
      check(record['draft'] == 'unrelated' && record['held'].single == 'kept');
      check(
        state.cat.select('PRAGMA integrity_check').single.values.single == 'ok',
      );
      if (last == 'draftBefore' || last == 'draftDuring') {
        check(record['canvases'][pid]['ops'].single['name'] == 'Unfinished');
        if (last == 'draftBefore') {
          state.beforeWorkspaceCommit = () => pause('draftDuring');
        }
        state.state(pid, sql);
        pause('draftAfter');
      }
      check(record['canvases']?[pid] == null);
      if (last == 'draftAfter') pause('draftAgain');
      if (last == 'draftAgain') {
        state.cat.execute('VACUUM');
        state.cat.execute('PRAGMA max_page_count=1');
        try {
          state.state(pid, {'draft': 'x' * 30000});
          throw StateError('Expected SQLITE_FULL');
        } on Problem catch (error) {
          check(error.code == 13);
        }
        pause('full');
      }
      check(last == 'full' && state.inventory().unresolved == false);
      state.close();
      signal('passed');
      return;
    }
    const filePhases = [
      'publication',
      'renamed',
      'copy',
      'checkpoint',
      'removed',
      'settled',
    ];
    if (last == 'recheck') {
      final again = Store('$root/recovery-probe');
      check(
        again.home()['revision'] == 1 &&
            again.history(again.projects().first['id']).length == 4,
      );
      again.close();
    }
    if (filePhases.contains(last)) {
      final index = filePhases.indexOf(last);
      final previous = Store('$root/files-$index');
      final home = previous.home();
      check(home['pendingFiles'] == 0);
      check(
        previous.cat.select('PRAGMA integrity_check').single.values.single ==
            'ok',
      );
      check(previous.cat.select('SELECT 1 FROM file_job').isEmpty);
      if (last == 'removed' || last == 'settled') {
        check(previous.projects().isEmpty);
      } else {
        final String pid = previous.projects().single['id'];
        previous.withDb(
          pid,
          (d) => check(
            d.select('PRAGMA integrity_check').single.values.single == 'ok',
          ),
        );
        check(previous.preference('copy:$pid') == null);
        check(!File('$root/files-$index/$pid.checkpoint').existsSync());
      }
      previous.close();
    }
    if (last == 'recheck' || filePhases.contains(last)) {
      final index = filePhases.indexOf(last) + 1;
      if (filePhases[index] == 'settled') {
        final again = Store('$root/files-4');
        check(again.home()['pendingFiles'] == 0 && again.projects().isEmpty);
        again.close();
        pause('settled');
      }
      final files = Store('$root/files-$index');
      files.onFileBoundary = (name) {
        if (name == filePhases[index]) pause(name);
      };
      final id = files.create('Practice');
      if (index == 2 || index == 3) {
        files.withDb(id, (db) => files.checkpoint(db, id));
      } else if (index == 4) {
        files.manage(id, 'archive');
        files.manage(id, 'delete');
      }
      throw StateError('Missing boundary');
    }
    final store = Store('$root/recovery-probe');
    if (last == "start") school(store, seed);
    final home = store.home();
    check(home['diagnostic'] == null);
    final String pid = home['project']['id'];
    final committed = last == 'commit' || last == 'recheck';
    final rev = committed ? 1 : 0;
    final phase = const [
      'start',
      'pending',
      'writing',
      'commit',
    ].indexOf(last == 'recheck' ? 'commit' : last);
    check(phase >= 0);
    if (phase == 0) {
      store.state(pid, {
        'draft': 'SELECT 13',
        'held': ['SELECT 12'],
      });
    } else {
      check(
        home['state']['draft'] == 'SELECT 13' &&
            home['state']['held'].single == 'SELECT 12',
      );
    }
    for (var repeat = 0; repeat < 2; repeat++) {
      check(store.home()['revision'] == rev);
      final items = store.history(pid);
      check(items.length == phase + 1);
      check(
        items.where((a) => a.error != null).length == (committed ? 2 : phase),
      );
      store.withDb(pid, (db) {
        check(
          read(
                db,
                Statement('SELECT marks FROM scores WHERE id=2'),
              ).rows.single.single ==
              (committed ? 95 : 92),
        );
        check(
          db
                  .select('SELECT count(*) FROM _orbit_receipts')
                  .single
                  .values
                  .single ==
              rev,
        );
        check(db.select('PRAGMA integrity_check').single.values.single == 'ok');
      });
    }
    if (committed) {
      store.close();
      if (last == 'commit') pause('recheck');
      signal('passed');
      return;
    }
    final plan =
        store.submit(pid, Statement('UPDATE scores SET marks=95 WHERE id=2'))
            as Review;
    store.apply(
      plan,
      afterPending: phase == 0 ? () => pause('pending') : null,
      beforeCommit: phase == 1 ? () => pause('writing') : null,
      afterCommit: () => pause('commit'),
    );
    signal('missed');
  } catch (e) {
    signal('failed-${e.runtimeType}');
  }
}
