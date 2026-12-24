part of 'design.dart';

typedef _Direction = (OrbitGlyph, String, Offset, LogicalKeyboardKey);
const _directions = <_Direction>[
  (OrbitGlyph.back, 'left', Offset(-32, 0), LogicalKeyboardKey.arrowLeft),
  (OrbitGlyph.forward, 'right', Offset(32, 0), LogicalKeyboardKey.arrowRight),
  (OrbitGlyph.up, 'up', Offset(0, -32), LogicalKeyboardKey.arrowUp),
  (OrbitGlyph.down, 'down', Offset(0, 32), LogicalKeyboardKey.arrowDown),
];

/// The gesture arena accepts short taps. A hold claims the sequence once,
/// then schedules only the next tick. A stalled frame cannot accumulate steps.
class _MoveButton extends StatefulWidget {
  const _MoveButton({
    required super.key,
    required this.state,
    required this.direction,
    required this.move,
  });
  final DesignerState state;
  final _Direction direction;
  final bool Function(Offset) move;
  @override
  State<_MoveButton> createState() => _MoveButtonState();
}

class _MoveButtonState extends State<_MoveButton> with WidgetsBindingObserver {
  final focus = FocusNode();
  Timer? tick;
  bool held = false, focused = false, hovered = false;
  int? pointer;
  Offset origin = Offset.zero;

  void stop() {
    tick?.cancel();
    tick = null;
    if (pointer == null) return;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(compete);
    WidgetsBinding.instance.removeObserver(this);
    widget.state.movePointer = null;
    widget.state.cancelHold = null;
    pointer = null;
  }

  void compete(PointerEvent event) {
    if (event is PointerDownEvent && event.pointer != pointer ||
        event is PointerSignalEvent) {
      stop();
    }
  }

  @override
  void didChangeMetrics() => stop();
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => stop();
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false ||
        !TickerMode.valuesOf(context).enabled) {
      stop();
    }
  }

  void down(PointerDownEvent event) {
    final state = widget.state;
    if (state.movePointer != null) {
      state.cancelHold?.call();
      return;
    }
    if (event.buttons != kPrimaryButton) return;
    focus.requestFocus();
    origin = event.position;
    state.movePointer = pointer = event.pointer;
    held = false;
    state.cancelHold = stop;
    GestureBinding.instance.pointerRouter.addGlobalRoute(compete);
    WidgetsBinding.instance.addObserver(this);
    tick = Timer(const Duration(milliseconds: 350), repeat);
  }

  void repeat() {
    held = true;
    if (pointer == null ||
        !focus.hasFocus ||
        !widget.move(widget.direction.$3)) {
      stop();
      return;
    }
    tick = Timer(const Duration(milliseconds: 110), repeat);
  }

  void stepOnce(Offset delta) {
    if (widget.state.movePointer == null) widget.move(delta);
  }

  @override
  void dispose() {
    stop();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.direction;
    final label = 'Move ${d.$2}';
    final colors = Theme.of(context).colorScheme;
    void once() => stepOnce(d.$3);
    return Semantics(
      button: true,
      label: label,
      onTap: once,
      child: Tooltip(
        message: label,
        triggerMode: TooltipTriggerMode.manual,
        excludeFromSemantics: true,
        child: FocusableActionDetector(
          focusNode: focus,
          mouseCursor: SystemMouseCursors.click,
          onFocusChange: (hasFocus) {
            if (!hasFocus) stop();
          },
          onShowFocusHighlight: (v) => setState(() => focused = v),
          onShowHoverHighlight: (v) => setState(() => hovered = v),
          shortcuts: {
            for (final item in _directions)
              SingleActivator(item.$4): _Nudge(item.$3),
          },
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                once();
                return null;
              },
            ),
            _Nudge: CallbackAction<_Nudge>(
              onInvoke: (intent) {
                stepOnce(intent.delta);
                return null;
              },
            ),
          },
          child: OrbitPress(
            enabled: true,
            child: Listener(
              onPointerDown: down,
              onPointerMove: (e) {
                if (pointer == e.pointer &&
                    ((origin - e.position).distance > kTouchSlop ||
                        !(Offset.zero & context.size!).contains(
                          e.localPosition,
                        ))) {
                  stop();
                }
              },
              onPointerCancel: (_) => stop(),
              onPointerUp: (e) {
                // Tap recognition follows dispatch of this event. Keep its owner
                // until the recognizer has resolved, but never run another timer.
                if (pointer == e.pointer) {
                  tick?.cancel();
                  scheduleMicrotask(() {
                    if (mounted && pointer == e.pointer) stop();
                  });
                }
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapCancel: stop,
                onTap: () {
                  final accepted = pointer != null && !held;
                  stop();
                  if (accepted) once();
                },
                child: Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: focused
                        ? Border.all(color: colors.primary, width: 2)
                        : null,
                    color: hovered
                        ? colors.primary.withValues(alpha: .08)
                        : null,
                  ),
                  child: OrbitIcon(d.$1, size: 20, color: colors.onSurface),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Nudge extends Intent {
  const _Nudge(this.delta);
  final Offset delta;
}
