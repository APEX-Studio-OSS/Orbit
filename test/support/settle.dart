import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wait for real transitions and queued frames. Only Orbit's intentional
/// repeating idle animation may remain, plus a passive overlay layout callback.
extension SettleOrbit on WidgetTester {
  Future<void> settleOrbit() async {
    if (binding is AutomatedTestWidgetsFlutterBinding &&
        binding.lifecycleState == null) {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    final limit = binding.clock.fromNowBy(const Duration(minutes: 1));
    int steady = 0;
    do {
      await pump(const Duration(milliseconds: 100));
      if (binding.clock.now().isAfter(limit)) {
        throw TestFailure(
          'Unexpected persistent frames in Orbit ${binding.transientCallbackCount} ${widgetList<AnimatedBuilder>(find.byType(AnimatedBuilder)).map((a) => a.animation).whereType<AnimationController>().where((c) => c.isAnimating).toList()}',
        );
      }
      // OverlayLayoutBuilder registers one scheduleNewFrame:false callback
      // on every frame when a mouse tooltip or selection overlay is attached.
      if (binding.transientCallbackCount <= 2 &&
          find.bySubtype<ProgressIndicator>().evaluate().isEmpty) {
        final mark = find.byKey(const ValueKey('idle-pulse'));
        if (mark.evaluate().length == 1) {
          final pulse = widget<AnimatedBuilder>(mark).animation;
          if (pulse is AnimationController && pulse.isAnimating) {
            if (++steady >= 8) return;
            continue;
          }
        }
      }
      steady = 0;
    } while (binding.hasScheduledFrame);
  }
}
