import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Keep an open editor connected when Android hides its IME during rotation.
/// Track the actual Flutter editor. A single Android view hosts many fields.
class KeyboardRotation extends StatefulWidget {
  const KeyboardRotation({super.key, required this.child});
  final Widget child;

  @override
  State<KeyboardRotation> createState() => _KeyboardRotationState();
}

class _KeyboardRotationState extends State<KeyboardRotation>
    with WidgetsBindingObserver {
  FlutterView? view;
  Size size = Size.zero;
  FocusNode? openEditor;
  Timer? restore;
  Timer? deadline;
  EditableTextState? rotating;
  bool scheduled = false;
  bool requested = false;
  bool reconnected = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(onPointer);
    HardwareKeyboard.instance.addHandler(onKey);
    FocusManager.instance.addListener(onFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = View.of(context);
    if (view != current) {
      cancel();
      view = current;
      size = current.physicalSize;
    }
  }

  void cancel() {
    restore?.cancel();
    restore = null;
    deadline?.cancel();
    deadline = null;
    rotating = null;
    requested = false;
    reconnected = false;
  }

  void onFocus() {
    cancel();
    openEditor = null;
  }

  void onPointer(PointerEvent event) {
    if (event is PointerDownEvent) cancel();
  }

  bool onKey(KeyEvent event) {
    if (event is KeyDownEvent) cancel();
    return false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      settle();
    } else if (state != AppLifecycleState.inactive) {
      onFocus();
    }
  }

  @override
  void didChangeMetrics() {
    final current = view;
    if (current == null || current.physicalSize.isEmpty) return;
    final before = size;
    size = current.physicalSize;
    final rotated =
        !before.isEmpty &&
        (before.width > before.height) != (size.width > size.height);
    if (rotated) {
      cancel();
      final previous = openEditor;
      openEditor = null;
      if (previous != null && previous.hasPrimaryFocus) {
        rotating = previous.context
            ?.findAncestorStateOfType<EditableTextState>();
        if (rotating != null) {
          deadline = Timer(const Duration(seconds: 4), cancel);
        }
      }
    }
    // Android can send a zero inset immediately before the new size, and
    // briefly reconnect the old keyboard during relayout. Only commit
    // visibility at frame boundaries, after the metrics reach the widget tree.
    if (scheduled) return;
    scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduled = false;
      if (!mounted || view != current) return;
      openEditor = current.viewInsets.bottom > current.viewPadding.bottom
          ? FocusManager.instance.primaryFocus
          : null;
      settle();
    });
  }

  void settle() {
    final editor = rotating;
    final current = view;
    if (editor == null || current == null) return;
    final visible = current.viewInsets.bottom > current.viewPadding.bottom;
    if (visible) reconnected = true;
    restore?.cancel();
    final delay = !visible && reconnected ? 80 : 380;
    restore = Timer(Duration(milliseconds: delay), () {
      if (WidgetsBinding.instance.lifecycleState ==
          AppLifecycleState.inactive) {
        return;
      }
      if (!mounted ||
          !editor.mounted ||
          !editor.widget.focusNode.hasPrimaryFocus ||
          editor.widget.readOnly ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          current.viewInsets.bottom > current.viewPadding.bottom ||
          ModalRoute.of(editor.context)?.isCurrent == false) {
        cancel();
        return;
      }
      // Android can cancel an early request while the old input channel is
      // still marked visible. Only a new attach-and-hide cycle may retry it.
      if (requested && !reconnected) return;
      if (reconnected) {
        cancel();
      } else {
        requested = true;
      }
      editor.requestKeyboard();
    });
  }

  @override
  void dispose() {
    cancel();
    FocusManager.instance.removeListener(onFocus);
    HardwareKeyboard.instance.removeHandler(onKey);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(onPointer);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
