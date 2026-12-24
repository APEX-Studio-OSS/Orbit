import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Flutter selection menus, cut, keyboard shortcuts and explicit Copy all
/// use this outbound platform method. Never observe clipboard changes.
class OrbitBinding extends WidgetsFlutterBinding {
  @override
  BinaryMessenger createBinaryMessenger() =>
      PrivateClipboard(super.createBinaryMessenger());
}

class PrivateClipboard extends BinaryMessenger {
  PrivateClipboard(this.delegate);
  final BinaryMessenger delegate;
  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    if (channel == 'flutter/platform' && message != null) {
      final call = SystemChannels.platform.codec.decodeMethodCall(message);
      if (call.method == 'Clipboard.setData') {
        return _write(call.arguments['text'] as String);
      }
    }
    return delegate.send(channel, message);
  }

  Future<ByteData> _write(String text) async {
    const codec = StandardMethodCodec();
    final response = await delegate.send(
      'com.orbit.apex/documents',
      codec.encodeMethodCall(MethodCall('privateCopy', text)),
    );
    if (response == null) throw MissingPluginException();
    codec.decodeEnvelope(response);
    return SystemChannels.platform.codec.encodeSuccessEnvelope(null);
  }

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) async {
    ui.channelBuffers.push(channel, data, callback ?? (_) {});
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      delegate.setMessageHandler(channel, handler);
}
