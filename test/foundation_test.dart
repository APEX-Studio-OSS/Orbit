import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/design.dart';
import 'package:orbit/domain/edit_session.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/engine/execution.dart';
import 'package:orbit/engine/policy.dart';
import 'package:orbit/engine/worker.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory root;
  late Store db;
  late String a, b, owner;
  void reopen() {
    db.close();
    db = Store(root.path)..chatId = owner;
  }

  void apply(String sql) => db.apply(db.submit(a, Statement(sql)) as Review);
  Json stage(List<Json> changes) {
    final home = db.home(reopen: true);
    final draft = <String, dynamic>{
      'pid': a,
      'chat': owner,
      'token': uid(),
      'schema': home['schema'],
      'revision': home['revision'],
      'done': 0,
      'ops': changes,
    };
    db.state(a, {
      'canvases': {a: draft},
      'draftTarget': a,
    });
    return draft;
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('orbit-foundation-');
    db = Store(root.path);
    a = db.create('Arrow');
    b = db.create('Ground', select: false);
    owner = uid();
    db.chatId = owner;
  });
  tearDown(() {
    db.close();
    root.deleteSync(recursive: true);
  });

  test(
    'A02 generation, selection, retry and receipt reject obsolete acknowledgements',
    () {
      final e =
          EditSession((chat: owner, database: a, revision: 1, schema: 'd'))
            ..base = {'chat': owner, 'pid': a, 'revision': 1, 'schema': 'd'}
            ..table = 'Books'
            ..editing = {'rid': 'r1', 'col': 'Name'};
      final old = e.begin(EditCommand.save)!;
      expect(e.begin(EditCommand.save), isNull);
      e.invalidate();
      e.editing = {'rid': 'r2', 'col': 'Name'};
      final fresh = e.begin(EditCommand.save)!;
      expect(e.committing(old), isFalse);
      expect(e.committing(fresh), isTrue);
      expect(e.finish(old, EditPhase.saved, attempt: old.id), isFalse);
      expect(e.finish(fresh, EditPhase.saved, attempt: old.id), isFalse);
      expect(e.finish(fresh, EditPhase.saved, attempt: fresh.id), isTrue);
      expect(e.receipt!.owner.database, a);
      e.finish(e.begin(EditCommand.discard)!, EditPhase.storageFailure);
      expect(e.phase, EditPhase.storageFailure);
      final uncertain = e.begin(EditCommand.save)!;
      e.finish(uncertain, EditPhase.outcomeUnknown);
      expect(e.begin(EditCommand.save), isNull);
      e.close();
      expect(e.begin(EditCommand.export), isNull);
    },
  );

  test(
    'A03 guarded readers keep unknown versions and malformed records byte exact',
    () {
      db.state(a, {'draft': 'SELECT 7', 'draftTarget': a});
      for (final corrupt in ['{"format":40}', '{"sessions":5}', '{']) {
        db.cat.execute('UPDATE chat SET state=? WHERE id=?', [corrupt, owner]);
        reopen();
        expect(
          () => db.home(reopen: true),
          throwsA(anyOf(isA<Problem>(), isA<FormatException>())),
        );
        expect(
          () => db.state(a, {}),
          throwsA(anyOf(isA<Problem>(), isA<FormatException>())),
        );
        expect(
          db.cat.select('SELECT state FROM chat WHERE id=?', [
            owner,
          ]).single['state'],
          corrupt,
        );
      }
    },
  );

  test(
    'A08 explicit typed resume keeps a saved table separate and rejects stale targets',
    () {
      apply("CREATE TABLE School(ID INTEGER PRIMARY KEY,Name TEXT)");
      final home = db.home(reopen: true);
      final session = <String, dynamic>{
        'table': 'School',
        'editing': {
          'mode': 'cell',
          'text': '  draft',
          'anchor': 1,
          'caret': 5,
          'rid': 'rid',
          'col': 'Name',
          'schema': home['schema'],
          'revision': home['revision'],
        },
      };
      db.state(a, {
        'draft': 'SELECT 19',
        'draftTarget': a,
        'sessions': {a: session},
      });
      db.chatId = uid();
      expect(db.home()['state']['sessions'], isNull);
      expect(db.pendingDesigns(b), isEmpty);
      final ResumeTarget target = db.pendingDesigns(a).single['target'];
      expect(target.chat, owner);
      expect(target.table, 'School');
      db.resumeOwned(target);
      expect(() => db.resumeOwned(target), throwsA(isA<Problem>()));
      reopen();
      expect(db.chatState(owner)['sessions'][a], session);
      expect(db.chatState(owner)['draft'], 'SELECT 19');
      db.deleteChat(owner, db.chatScope(owner)['stamp']);
      expect(() => db.resumeOwned(target), throwsA(isA<Problem>()));
    },
  );
  test(
    'A09 A10 exact text null empty special labels numeric and escaped snapshot across two starts',
    () {
      apply('CREATE TABLE Exact(ID INTEGER PRIMARY KEY,V TEXT NOT NULL)');
      const strings = [
        'NULL',
        '"NULL"',
        '',
        '""',
        'Auto',
        'Required',
        'Default',
        'Unset',
        '001',
        "O'Brien",
        ' before ',
        'A\tB',
        'A\nB',
        'বাংলা',
        '👩🏽‍🎓',
      ];
      expect(
        [null, ...strings].map(display).toSet(),
        hasLength(strings.length + 1),
      );
      expect(
        [null, ...strings].map(spokenValue).toSet(),
        hasLength(strings.length + 1),
      );
      final draft = stage([
        for (final s in strings)
          {
            'kind': 'insert',
            'table': 'Exact',
            'id': uid(),
            'patch': {'V': s},
          },
      ]);
      final review = db.reviewDesign(a, draft, 'Exact', 0);
      for (final s in strings) {
        expect(review.plan.source, contains(literal(s)));
      }
      db.apply(review, direct: true);
      for (var i = 0; i < 2; i++) {
        reopen();
        final grid = db.withDb(
          a,
          (d) =>
              read(d, Statement('SELECT V,typeof(V) FROM Exact ORDER BY ID')),
        );
        expect(grid.rows, [
          for (final s in strings) [s, 'text'],
        ]);
        expect(grid.text.split('\n').skip(1), [
          for (final s in strings) '${jsonEncode(s)}\t"text"',
        ]);
      }
      expect(
        typedInput('INTEGER', '-9223372036854775808'),
        -9223372036854775808,
      );
      expect(typedInput('INTEGER', '9223372036854775807'), 9223372036854775807);
      expect(typedInput('REAL', '-7.25'), -7.25);
      const f = Field('v', 'INTEGER', false, true, null, null);
      final bad = CellValue.edit(f, insert: true, changed: true, raw: '-');
      expect(bad.kind, ValueKind.unfinished);
      expect(bad.raw, '-');
      expect(
        recoverableFields({
          'text': '  copy\n',
          'old': 'secret',
          'rid': 'id',
          'undo': ['prior'],
        }),
        [('Value', '  copy\n')],
      );
      expect(
        Grid(
          ['v'],
          [
            [null],
            [''],
            ['NULL'],
            ['"'],
          ],
        ).text,
        '"v"\nNULL\n""\n"NULL"\n"\\""',
      );
    },
  );

  for (final order in ['chat-first', 'database-first', 'full', 'no-design']) {
    test(
      'A11 scoped removal $order keeps Ground and rejects recreation after two restarts',
      () {
        apply('CREATE TABLE School(ID INTEGER PRIMARY KEY)');
        db.state(a, {
          'draftTarget': a,
          'draft': 'private-a',
          'parkedSql': {
            b: {'draftTarget': b, 'draft': 'keep-b'},
          },
          if (order != 'no-design')
            'sessions': {
              a: {
                'table': 'School',
                'detached': [
                  {
                    'table': 'School',
                    'editing': {'text': 'private-cell'},
                  },
                ],
              },
            },
        });
        final old = db.chatState(owner);
        final credit = db.activity();
        if (order == 'chat-first') {
          db.deleteChat(owner, db.chatScope(owner)['stamp']);
          expect(db.retainedDesigns(a), hasLength(1));
        }
        db.manage(a, 'archive');
        final scope = db.privateScope(a);
        db.manage(a, order == 'full' ? 'deleteAll' : 'delete', scope['stamp']);
        if (order != 'full') {
          final copy = db.orphanCopies().singleWhere((r) => r['pid'] == a);
          if (order != 'no-design') {
            expect(jsonEncode(copy['fields']), contains('private-cell'));
          }
          db.removeOrphan(a, copy['stamp']);
        }
        expect(() => db.state(a, old), throwsA(isA<Problem>()));
        expect(db.create('Arrow', select: false), isNot(a));
        for (var i = 0; i < 2; i++) {
          reopen();
          expect(
            db.cat.select('SELECT * FROM attempt WHERE pid=?', [a]),
            isEmpty,
          );
          expect(db.retainedDesigns(a), isEmpty);
          expect(db.orphanCopies().where((r) => r['pid'] == a), isEmpty);
          for (final table in ['preference', 'chat', 'project', 'attempt']) {
            expect(
              jsonEncode(
                db.cat
                    .select('SELECT * FROM $table')
                    .map((r) => r.values.toList())
                    .toList(),
              ),
              isNot(contains('private-')),
            );
          }
          if (order != 'chat-first') {
            expect(jsonEncode(db.chatState(owner)), contains('keep-b'));
          }
          expect(db.activity(), credit);
          expect(
            db.withDb(
              b,
              (d) => d.select('PRAGMA integrity_check').single.values.single,
            ),
            'ok',
          );
        }
      },
    );
  }
  test(
    'A11 remove designs explicitly with chat, preserve applied work and aggregate activity',
    () {
      apply('CREATE TABLE School(ID INTEGER PRIMARY KEY)');
      apply('INSERT INTO School VALUES(2)');
      db.state(a, {
        'sessions': {
          a: {
            'editing': {'text': 'private'},
          },
        },
      });
      final credit = db.activity();
      db.deleteChat(owner, db.chatScope(owner)['stamp'], retain: false);
      reopen();
      expect(db.retainedDesigns(a), isEmpty);
      expect(db.activity(), credit);
      expect(
        db.withDb(a, (d) => d.select('SELECT ID FROM School').single['ID']),
        2,
      );
    },
  );
  test(
    'A12 actual limits, real SQLITE_FULL, read-only rollback and unknown causes',
    () {
      final inventory = db.inventory();
      expect(inventory.shared.limit, 32768);
      expect(inventory.practices[a]!.limit, 2048);
      expect(
        inventory.practices[a]!.maxBytes,
        2048 * inventory.practices[a]!.size,
      );
      for (final shared in [false, true]) {
        final d = shared ? db.cat : db.open(a);
        try {
          if (shared) d.execute('VACUUM');
          d.execute('PRAGMA max_page_count=1');
          expect(
            () => transaction(
              d,
              () => d.execute('CREATE TABLE exhausted(v TEXT)'),
            ),
            throwsA(
              isA<Problem>().having(
                (e) => e.message,
                'limit',
                contains(shared ? 'shared workspace' : 'practice database'),
              ),
            ),
          );
          expect(d.select('PRAGMA integrity_check').single.values.single, 'ok');
        } finally {
          if (!shared) d.close();
        }
      }
      expect(
        failure(
          const FileSystemException('synthetic', null, OSError('capacity', 28)),
        ).message,
        contains('Device storage'),
      );
      expect(
        failure(
          SqliteException(extendedResultCode: 776, message: 'synthetic'),
        ).message,
        contains('journal'),
      );
      expect(
        failure(
          SqliteException(extendedResultCode: 13, message: 'synthetic'),
        ).message,
        isNot(contains('Free space')),
      );
    },
  );

  test(
    'A13 unresolved checkpoint kept until receipt verification, unrelated temp is preserved',
    () {
      apply('CREATE TABLE School(ID INTEGER PRIMARY KEY)');
      final other = File('${root.path}/unknown.tmp')..writeAsStringSync('keep');
      final plan =
          db.submit(a, Statement('ALTER TABLE School RENAME TO Classes'))
              as Review;
      expect(
        () => db.apply(plan, afterCommit: () => throw StateError('stopped')),
        throwsStateError,
      );
      expect(db.inventory().unresolved, isTrue);
      final backup = File('${root.path}/$a.checkpoint');
      expect(backup.existsSync(), isTrue);
      reopen();
      db.home(reopen: true);
      db.withDb(a, (d) => db.retireCheckpoint(d, a));
      expect(backup.existsSync(), isFalse);
      expect(other.existsSync(), isTrue);
      expect(db.inventory().unresolved, isFalse);
    },
  );
  test(
    'A14 real worker Stop and progress deadline preserve history and release the connection',
    () async {
      apply('CREATE TABLE Numbers(n INTEGER PRIMARY KEY)');
      db.withDb(
        a,
        (d) => transaction(d, () {
          for (var i = 0; i < 200; i++) {
            d.execute('INSERT INTO Numbers VALUES(?)', [i]);
          }
        }),
      );
      final count = db.history(a).length;
      final repo = Repository(root.path);
      for (final cancel in [true, false]) {
        final watch = Stopwatch()..start();
        final pending = repo.call('submit', a, {
          '_chat': owner,
          'plan': Statement(
            'SELECT COUNT(*) FROM Numbers a, Numbers b, Numbers c, Numbers d, Numbers e',
          ),
        });
        if (cancel) repo.stop();
        await expectLater(
          pending,
          throwsA(isA<Problem>().having((p) => p.code, 'interrupt', 9)),
        );
        watch.stop();
        expect(
          watch.elapsedMilliseconds,
          cancel ? lessThan(4000) : greaterThanOrEqualTo(4000),
        );
        expect(db.history(a), hasLength(count));
        expect(db.inventory().unresolved, isFalse);
        // ignore: avoid_print
        print(
          'worker interrupt cancel=$cancel elapsedMs=${watch.elapsedMilliseconds}',
        );
      }
      final ok =
          await repo.call('submit', a, {
                '_chat': owner,
                'plan': Statement('SELECT COUNT(*) FROM Numbers'),
              })
              as Attempt;
      expect(ok.result!.rows.single.single, 200);
      expect(db.history(a), hasLength(count + 1));
    },
  );
  test('A14 SQL and encoded row limits and refusal of privileged access', () {
    expect(Policy('SELECT 1${' ' * 32760}').read, isTrue);
    expect(() => Policy('SELECT 1${' ' * 32761}'), throwsA(isA<Problem>()));
    for (final s in [
      'ATTACH DATABASE 1 AS z',
      'SELECT 1;SELECT 2',
      'PRAGMA trusted_schema=ON',
      'DELETE FROM School',
    ]) {
      expect(() => Policy(s), throwsA(isA<Problem>()));
    }
    db.withDb(a, (d) {
      final stmt = d.prepare('SELECT ?');
      try {
        expect(preview(stmt, ['x' * 65532]).more, isFalse);
        final next = preview(stmt, ['x' * 65533]);
        expect(next.more, isTrue);
        expect(next.rows, isEmpty);
      } finally {
        stmt.close();
      }
    });
  });
  test('A15 ID-only defaults are a separate explicit insert intent', () {
    apply('CREATE TABLE OnlyKey(ID INTEGER PRIMARY KEY)');
    final op = <String, dynamic>{
      'id': uid(),
      'table': 'OnlyKey',
      'kind': 'insert',
      'patch': <String, dynamic>{},
      'defaults': true,
    };
    final draft = stage([op]);
    final plan = db.reviewDesign(a, draft, 'OnlyKey', 0);
    expect(plan.plan.source, contains('DEFAULT VALUES'));
    expect(db.withDb(a, (d) => d.select('SELECT ID FROM OnlyKey')), isEmpty);
    db.apply(plan, direct: true);
    reopen();
    expect(
      db.withDb(a, (d) => d.select('SELECT ID FROM OnlyKey').single['ID']),
      1,
    );
  });
}
