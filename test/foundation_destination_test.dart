import 'support/settle.dart';
import 'support/clipboard_check.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/settings/settings.dart';

void main() {
  testWidgets(
    'SETTINGS nonempty destination invokes failing external launcher, offers exact offline copy',
    (t) async {
      final attempted = <String>[];
      final mirror = ClipboardCheck(t);
      String? clipboard;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'Clipboard.setData') {
          clipboard = c.arguments['text'];
          mirror.forward(c);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      const address = 'https://orbit.example.invalid/studio';
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AboutSection(
                info: Future.value({
                  'links': {'studio': address},
                }),
                launch: (key) async {
                  attempted.add(key);
                  throw PlatformException(
                    code: 'website',
                    message: 'internal-details',
                  );
                },
              ),
            ),
          ),
        ),
      );
      await t.settleOrbit();
      Future<void> click(String label) async {
        final f = label == 'APEX Studio'
            ? find.textContaining(label, findRichText: true)
            : find.text(label);
        await t.ensureVisible(f);
        await t.settleOrbit();
        await t.tap(f);
        await t.settleOrbit();
      }

      await click('APEX Studio');
      expect(attempted, ['studio']);
      expect(find.textContaining('Couldn’t open a browser'), findsOneWidget);
      expect(find.textContaining('internal-details'), findsNothing);
      await click('Copy Link');
      expect(clipboard, address);
      await mirror.verify(address, 1);
      expect(attempted, ['studio']);
      await t.pumpWidget(const SizedBox());
    },
  );
}
