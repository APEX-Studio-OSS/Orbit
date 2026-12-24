import 'support/settle.dart';
import 'support/clipboard_check.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/main.dart';
import 'fix9_windows_test.dart' show press;
import 'recovery_widgets_test.dart' show ControlledRepository;

void main() {
  testWidgets(
    'R2b detached copy, cancellation, failed write and retry preserve the other chat and database',
    (t) async {
      final root = Directory.systemTemp.createTempSync('orbit-owner');
      final db = Store(root.path);
      final repo = ControlledRepository(root.path);
      addTearDown(() {
        db.close();
        root.deleteSync(recursive: true);
      });
      final a = db.create('Arrow');
      final b = db.create('Ground', select: false);
      final other = uid(), owner = uid();
      for (final (id, chat) in [(b, other), (a, owner)]) {
        db.chatId = chat;
        expect(db.home(select: id)['project']['id'], id);
        for (final table in ['School', 'Books']) {
          db.apply(
            db.submit(id, Statement('CREATE TABLE $table(Name TEXT)'))
                as Review,
          );
        }
        db.state(id, {
          'design': true,
          'draft': 'SELECT ${id == a ? 71 : 82}',
          'draftTarget': id,
          'sessions': {
            id: {
              'detached': [
                for (final name in ['School', 'Books'])
                  {
                    'table': name,
                    'editing': {'text': '$name $chat'},
                  },
              ],
            },
          },
        });
      }
      final originalOther = db.chatState(other);
      final mirror = ClipboardCheck(t);
      String? copied;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'];
          mirror.forward(call);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await t.pumpWidget(Orbit(repo));
      await t.settleOrbit();
      await press(t, find.byTooltip('Menu'));
      await press(
        t,
        find.text(
          db.recent().firstWhere((chat) => chat['id'] == owner)['title'],
        ),
      );
      await press(t, find.text('Design · Arrow'));
      expect(find.byTooltip('Unavailable drafts'), findsNothing);
      Future<void> choose(String text) => press(t, find.text(text).first);
      List detached() => db.chatState(owner)['sessions'][a]['detached'];
      await choose('Copy Value');
      expect(copied, 'School $owner');
      await mirror.verify('School $owner', 1);
      expect(copied, isNot(contains(other)));
      await choose('Discard Value');
      await choose('Cancel');
      expect(detached(), hasLength(2));
      expect(copied, 'School $owner');
      await mirror.verify('School $owner', 1);
      await choose('Discard Value');
      repo.failSaves = true;
      await choose('Discard');
      expect(detached(), hasLength(2));
      expect(db.chatState(other), originalOther);
      expect(copied, 'School $owner');
      await mirror.verify('School $owner', 1);
      expect(find.text('Discard Value'), findsNWidgets(2));
      repo.failSaves = false;
      if (find.text('Retry').hitTestable().evaluate().isNotEmpty) {
        await choose('Retry');
      }
      await t.pump(const Duration(seconds: 6));
      await t.settleOrbit();
      await choose('Discard Value');
      await choose('Discard');
      expect(detached().single['editing']['text'], 'Books $owner');
      expect(db.chatState(owner)['draft'], 'SELECT 71');
      await choose('Discard Value');
      await t.pumpWidget(const SizedBox());
      for (var i = 0; i < 2; i++) {
        final check = Store(root.path);
        try {
          expect(check.chatState(other), originalOther);
          final state = check.chatState(owner);
          expect(
            state['sessions'][a]['detached'].single['editing']['text'],
            'Books $owner',
          );
          expect(state['draft'], 'SELECT 71');
          expect(state['draftTarget'], a);
          expect(
            check.cat
                .select('SELECT has_draft FROM chat WHERE id=?', [owner])
                .single
                .values
                .single,
            1,
          );
        } finally {
          check.close();
        }
      }
    },
  );
}
