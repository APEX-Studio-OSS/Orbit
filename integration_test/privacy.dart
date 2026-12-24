import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/private_clipboard.dart';
import 'package:orbit/app/workspace.dart' show documents;
import 'package:orbit/domain/models.dart';

void main() {
  const probe = MethodChannel('orbit/fixture');
  testWidgets(
    'A10 Android exact private clipboard and sensitive metadata for selection, SQL, cells and result',
    (t) async {
      final bridge = PrivateClipboard(t.binding.defaultBinaryMessenger);
      for (final text in [
        'SELECT 42;',
        '001',
        '  hello\nবাংলা ✅',
        '',
        'NULL',
        '"NULL"',
        '""',
        Grid(
          ['v'],
          [
            [null],
            [''],
            ['\n'],
          ],
        ).text,
      ]) {
        final encoded = SystemChannels.platform.codec.encodeMethodCall(
          MethodCall('Clipboard.setData', {'text': text}),
        );
        final reply = await bridge.send('flutter/platform', encoded);
        expect(reply, isNotNull);
        expect(await probe.invokeMethod<bool>('match', text), isTrue);
        expect(await probe.invokeMethod<bool>('match', 'unexpected'), isFalse);
      }
    },
  );
  testWidgets(
    'A17 native photo decode, rotation, size and metadata and the exact approved browser allowlist',
    (t) async {
      expect(await probe.invokeMethod<bool>('avatar'), isTrue);
      final info = await documents.invokeMapMethod<String, dynamic>(
        'buildInfo',
      );
      expect(info!['links'], {
        'studio': 'https://apexstudiooss.com/',
        'privacy': 'https://apexstudiooss.com/store/orbit/privacy/',
        'support': 'https://apexstudiooss.com/store/orbit/support/',
        'terms': 'https://apexstudiooss.com/store/orbit/terms/',
      });
      for (final key in [
        'orbit',
        'https://apexstudiooss.com/',
        'STUDIO',
        'studio?query=disallowed',
        'privacy?unexpected',
        'terms/',
        'Support',
        'https://apexstudiooss.com/store/orbit/privacy/',
        'https://apexstudiooss.com/store/orbit/terms/',
        'https://apexstudiooss.com/store/orbit/support/',
        'unrecognized',
      ]) {
        await expectLater(
          documents.invokeMethod<void>('website', key),
          throwsA(
            isA<PlatformException>().having(
              (e) => e.code,
              'code',
              'unavailable',
            ),
          ),
        );
      }
      expect(await documents.invokeMethod<bool>('takeTile'), isFalse);
    },
  );
}
