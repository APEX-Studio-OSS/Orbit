import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/private_clipboard.dart';

/// Exercise the production outbound dispatcher from real UI actions. Only
/// the synthetic debug build can compare the system clip and metadata.
class ClipboardCheck {
  final WidgetTester tester;
  ClipboardCheck(this.tester);
  Future<void>? _sent;
  int writes = 0;
  void forward(MethodCall call) {
    writes++;
    if (!Platform.isAndroid) return;
    final bridge = PrivateClipboard(tester.binding.defaultBinaryMessenger);
    final payload = SystemChannels.platform.codec.encodeMethodCall(call);
    _sent = bridge.send('flutter/platform', payload)!.then((result) {
      expect(result, isNotNull);
      SystemChannels.platform.codec.decodeEnvelope(result!);
    });
  }

  Future<void> verify(String text, int count) async {
    expect(writes, count);
    if (!Platform.isAndroid) return;
    await _sent;
    expect(
      await const MethodChannel(
        'orbit/fixture',
      ).invokeMethod<bool>('match', text),
      isTrue,
    );
  }
}
