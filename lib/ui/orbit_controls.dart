import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'orbit_icons.dart';

/// Local timing only. Avoid applying an implicit animation to every grid cell.
abstract final class OrbitMotion {
  static const ease = Cubic(.32, .08, .25, 1);
  static const settle = ease;
  static const exit = Cubic(.4, 0, 1, 1);

  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  static Duration _time(BuildContext context, int milliseconds) =>
      reduced(context) ? Duration.zero : Duration(milliseconds: milliseconds);

  static Duration press(BuildContext c) => _time(c, 130);
  static Duration selection(BuildContext c) => _time(c, 195);
  static Duration toolbar(BuildContext c) => _time(c, 190);
  static Duration card(BuildContext c) => _time(c, 250);
  static Duration slide(BuildContext c) => _time(c, 300);
  static AnimationStyle sheetStyle(BuildContext c) => reduced(c)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: Duration(milliseconds: 300),
          reverseDuration: Duration(milliseconds: 230),
        );
  static Duration search(BuildContext c) => _time(c, 260);
  static Duration focusTable(BuildContext c) => _time(c, 245);

  // Android owns the interactive gesture (including cancellation). For
  // ordinary pushes and pops its fallback is a directional slide and fade.
  static PageRoute<T> page<T>(BuildContext context, WidgetBuilder builder) {
    final duration = slide(context);
    const transition = PredictiveBackPageTransitionsBuilder();
    late final PageRouteBuilder<T> route;
    route = PageRouteBuilder<T>(
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      pageBuilder: (context, _, _) => builder(context),
      transitionsBuilder: (context, animation, secondary, child) {
        if (slide(context) == Duration.zero) return child;
        if (route.popGestureInProgress) {
          return transition.buildTransitions<T>(
            route,
            context,
            animation,
            secondary,
            child,
          );
        }
        final movement = animation.drive(CurveTween(curve: ease));
        return SlideTransition(
          textDirection: Directionality.of(context),
          position: movement.drive(
            Tween(begin: const Offset(.10, 0), end: Offset.zero),
          ),
          child: FadeTransition(opacity: movement, child: child),
        );
      },
    );
    return route;
  }
}

/// Keeps button semantics, keyboard activation and system focus behavior.
/// The 48 dp target stays fixed while the picture responds to pointer pressure.
class OrbitAction extends StatelessWidget {
  const OrbitAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.color,
    this.background,
    this.size = 20,
    this.selected = false,
  });

  final String label;
  final OrbitGlyph icon;
  final VoidCallback? onPressed;
  final Color? color;
  final Color? background;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = color ?? (selected ? colors.primary : colors.onSurface);
    return SizedBox.square(
      dimension: 48,
      child: IconButton(
        tooltip: label,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          padding: EdgeInsets.zero,
          focusColor: colors.primary.withValues(alpha: .25),
          shape: const CircleBorder(),
          splashFactory: NoSplash.splashFactory,
          foregroundColor: foreground,
          backgroundColor:
              background ??
              (selected
                  ? colors.primary.withValues(alpha: .1)
                  : Colors.transparent),
        ),
        icon: OrbitIcon(
          icon,
          size: size,
          color: onPressed == null
              ? colors.onSurface.withValues(alpha: .4)
              : foreground,
        ),
      ).responsive(),
    );
  }
}

class OrbitPair extends StatelessWidget {
  const OrbitPair({
    super.key,
    required this.first,
    required this.second,
    required this.secondActive,
    this.progress,
    this.compact = false,
    required this.onChanged,
  });
  final String first, second;
  final bool secondActive;
  final Animation<double>? progress;
  final bool compact;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget half(String label, bool value) {
      final chosen = secondActive == value;
      return Expanded(
        child: Semantics(
          selected: chosen,
          inMutuallyExclusiveGroup: true,
          button: true,
          child: OrbitInk(
            onTap: () {
              if (!chosen || progress != null) onChanged(value);
            },
            customBorder: const StadiumBorder(),
            child: Container(
              alignment: Alignment.center,
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
              child: AnimatedDefaultTextStyle(
                duration: progress == null
                    ? OrbitMotion.selection(context)
                    : Duration.zero,
                curve: OrbitMotion.ease,
                style: DefaultTextStyle.of(context).style.merge(
                  TextStyle(
                    fontSize: compact ? 13 : 14,
                    fontWeight: FontWeight.w600,
                    color: chosen ? colors.onSurface : colors.onSurfaceVariant,
                  ),
                ),
                child: Text(label, textAlign: TextAlign.center),
              ),
            ),
          ),
        ),
      );
    }

    final motion = progress;
    final thumb = FractionallySizedBox(
      widthFactor: .5,
      heightFactor: 1,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: colors.surface,
          ),
        ),
      ),
    );
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: Padding(
            padding: EdgeInsets.symmetric(
              vertical: compact
                  ? 2.5
                  : motion == null
                  ? 0
                  : 1.2,
            ),
            child: Material(
              color: colors.surfaceContainerHigh,
              shape: StadiumBorder(
                side: BorderSide(color: colors.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: motion == null
                  ? AnimatedAlign(
                      alignment: secondActive
                          ? AlignmentDirectional.centerEnd
                          : AlignmentDirectional.centerStart,
                      curve: OrbitMotion.ease,
                      duration: OrbitMotion.selection(context),
                      child: thumb,
                    )
                  : AnimatedBuilder(
                      animation: motion,
                      child: thumb,
                      builder: (_, child) => Align(
                        alignment: AlignmentDirectional(
                          motion.value * 2 - 1,
                          0,
                        ),
                        child: child,
                      ),
                    ),
            ),
          ),
        ),
        Material(
          color: Colors.transparent,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [half(first, false), half(second, true)],
            ),
          ),
        ),
      ],
    );
  }
}

// For status, hint and toolbar labels only. The old control immediately
// loses hit testing and accessibility focus. Never transition an editor,
// entire scrollable, draft controller or live SQL result with this widget.
class OrbitSwap extends StatelessWidget {
  const OrbitSwap({super.key, required this.identity, required this.child});
  final Object identity;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = OrbitMotion.toolbar(context);
    if (duration == Duration.zero) return child;
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: OrbitMotion.press(context),
      switchInCurve: OrbitMotion.ease,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: animation.drive(
            Tween<Offset>(begin: const Offset(0, .045), end: Offset.zero),
          ),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.center,
        children: [
          for (final old in previous)
            Positioned.fill(
              child: ExcludeFocus(
                child: ExcludeSemantics(
                  child: IgnorePointer(child: Center(child: old)),
                ),
              ),
            ),
          ?current,
        ],
      ),
      child: KeyedSubtree(key: ValueKey(identity), child: child),
    );
  }
}

/// Bypass the animation entirely when motion is reduced. A zero-duration
/// AnimatedSize can invalidate its own layout during the size change.
class OrbitExpansion extends StatelessWidget {
  const OrbitExpansion({
    super.key,
    required this.child,
    this.alignment = Alignment.topCenter,
  });
  final Widget child;
  final Alignment alignment;
  @override
  Widget build(BuildContext context) {
    final time = OrbitMotion.card(context);
    if (time == Duration.zero) return child;
    return AnimatedSize(
      duration: time,
      curve: OrbitMotion.ease,
      alignment: alignment,
      child: child,
    );
  }
}

/// Visual feedback only. The existing button owns focus, gestures, semantics,
/// keyboard shortcuts, hit area and the sole callback that performs its action.
/// Observe only active pointers. Never enter the gesture arena or delay a tap.
class OrbitPress extends StatefulWidget {
  const OrbitPress({
    super.key,
    required this.child,
    required this.enabled,
    this.tint,
    this.radius = const BorderRadius.all(Radius.circular(100)),
  });

  final Widget child;
  final bool enabled;
  final Color? tint;
  final BorderRadius radius;

  @override
  State<OrbitPress> createState() => _OrbitPressState();
}

class _OrbitPressState extends State<OrbitPress>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _amount;
  int? _pointer;
  Offset _origin = Offset.zero;
  bool _visible = true;
  bool _reduce = false;

  @override
  void initState() {
    super.initState();
    _amount = AnimationController(vsync: this)
      ..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && _pointer == null) {
          _observe(false);
        }
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _reduce = OrbitMotion.reduced(context);
    if (!_visible || ModalRoute.isCurrentOf(context) == false) _reset();
    if (_reduce && _amount.isAnimating) {
      _amount.value = _pointer == null ? 0 : 1;
    }
  }

  @override
  void didUpdateWidget(OrbitPress oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A synchronous guard can disable a button between up and first paint.
    // Cancel an outstanding down, but let an accepted release finish.
    if (!widget.enabled && oldWidget.enabled && _pointer != null) {
      _reset();
    }
  }

  // A field action may be inside an interactive table card. Pointer events
  // travel from leaf to root. Only the innermost surface paints each down.
  // Weak keys expire with the event, independently of pointer IDs or routes.
  static final _painted = Expando<bool>();

  void _down(PointerDownEvent e) {
    if (!_visible ||
        !widget.enabled ||
        _pointer != null ||
        (e.buttons & kPrimaryButton) == 0) {
      return;
    }
    final event = e.original ?? e;
    if (_painted[event] == true) return;
    _painted[event] = true;
    _pointer = e.pointer;
    _origin = e.position;
    _observe(true);
    if (_reduce) {
      _amount.value = 1;
      return;
    }
    _amount.animateTo(
      1,
      duration: const Duration(milliseconds: 100),
      curve: Curves.easeOutCubic,
    );
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    if ((e.position - _origin).distance > kTouchSlop ||
        !(Offset.zero & context.size!).contains(e.localPosition)) {
      _release(e, cancelled: true);
    }
  }

  bool _observing = false;
  void _observe(bool active) {
    if (active == _observing) return;
    _observing = active;
    if (active) {
      WidgetsBinding.instance.addObserver(this);
    } else {
      WidgetsBinding.instance.removeObserver(this);
    }
  }

  void _release(PointerEvent e, {required bool cancelled}) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (!_visible || !widget.enabled || _reduce) {
      _reset();
      return;
    }
    // A quick down/up pair can arrive before the first animation frame.
    // Give a real release a visible start. Never delay or trigger the action.
    if (!cancelled && _amount.value < .68) _amount.value = .68;
    if (_amount.value == 0) {
      _reset();
      return;
    }
    _amount.animateBack(
      0,
      duration: Duration(milliseconds: cancelled ? 80 : 155),
      curve: Curves.easeOutQuad,
    );
  }

  void _reset() {
    _pointer = null;
    _observe(false);
    if (_amount.isAnimating || _amount.value != 0) _amount.value = 0;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _reset();
  }

  @override
  void dispose() {
    // A pointer route can outlive the control when Done, a tab switch or
    // navigation removes it during a hold. Disown late move/up events.
    _pointer = null;
    _observe(false);
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tint = widget.tint ?? theme.colorScheme.primary;
    final contrast = MediaQuery.highContrastOf(context);
    final opacity = contrast
        ? .20
        : theme.brightness == Brightness.dark
        ? .14
        : .10;
    final control = widget.child;
    // Material buttons set highlightColor to transparent and implement
    // pressure with a splash. List tiles also have an independent highlight.
    // Scope suppression to this boundary so fields and plain InkWells elsewhere
    // retain their platform feedback.
    final child = control is InkWell
        ? control
        : Theme(
            data: theme.copyWith(
              splashFactory: NoSplash.splashFactory,
              highlightColor: Colors.transparent,
              splashColor: Colors.transparent,
            ),
            child: control,
          );
    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: (event) => _release(event, cancelled: false),
      onPointerCancel: (event) => _release(event, cancelled: true),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              widget.enabled &&
              _visible &&
              _pointer == null &&
              const [
                LogicalKeyboardKey.enter,
                LogicalKeyboardKey.numpadEnter,
                LogicalKeyboardKey.space,
              ].contains(event.logicalKey)) {
            _observe(true);
            _amount.value = 1;
            _amount.animateBack(
              0,
              duration: Duration(milliseconds: _reduce ? 70 : 155),
              curve: _reduce ? const Threshold(1) : Curves.easeOutQuad,
            );
          }
          return KeyEventResult.ignored;
        },
        child: CustomPaint(
          foregroundPainter: _PressurePaint(
            _amount,
            tint,
            opacity,
            widget.radius,
          ),
          child: child,
        ),
      ),
    );
  }
}

class _PressurePaint extends CustomPainter {
  _PressurePaint(this.amount, this.tint, this.opacity, this.radius)
    : super(repaint: amount);
  final Animation<double> amount;
  final Color tint;
  final double opacity;
  final BorderRadius radius;
  @override
  void paint(Canvas canvas, Size size) {
    if (amount.value == 0) return;
    canvas.drawRRect(
      radius.toRRect(Offset.zero & size),
      Paint()..color = tint.withValues(alpha: opacity * amount.value),
    );
  }

  @override
  bool shouldRepaint(_PressurePaint old) =>
      old.amount != amount ||
      old.radius != radius ||
      old.tint != tint ||
      old.opacity != opacity;
}

/// Apply at the button boundary, outside its painted fill and padding.
extension OrbitButtonMotion on ButtonStyleButton {
  Widget responsive() => OrbitPress(enabled: enabled, child: this);
}

extension OrbitIconMotion on IconButton {
  Widget responsive() => OrbitPress(enabled: onPressed != null, child: this);
}

extension OrbitChipMotion on ChoiceChip {
  Widget responsive() => OrbitPress(enabled: onSelected != null, child: this);
}

extension OrbitTileMotion on ListTile {
  Widget responsive() => OrbitPress(
    enabled: enabled && (onTap != null || onLongPress != null),
    radius: BorderRadius.zero,
    child: this,
  );
}

/// Leave the ink target, semantics and keyboard activation at full size.
class OrbitInk extends StatelessWidget {
  const OrbitInk({
    super.key,
    required this.onTap,
    required this.child,
    this.customBorder,
    this.tint,
    this.borderRadius,
    this.focusNode,
    this.onLongPress,
    this.onSecondaryTap,
    this.canRequestFocus = true,
    this.excludeFromSemantics = false,
    this.onTapUp,
  });
  final VoidCallback? onTap, onLongPress, onSecondaryTap;
  final bool canRequestFocus, excludeFromSemantics;
  final GestureTapUpCallback? onTapUp;
  final Widget child;
  final Color? tint;
  final ShapeBorder? customBorder;
  final BorderRadius? borderRadius;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => OrbitPress(
    enabled: onTap != null || onLongPress != null || onSecondaryTap != null,
    tint: tint,
    radius:
        borderRadius ?? BorderRadius.circular(customBorder == null ? 0 : 100),
    child: InkWell(
      highlightColor: Colors.transparent,
      splashFactory: NoSplash.splashFactory,
      focusNode: focusNode,
      canRequestFocus: canRequestFocus,
      excludeFromSemantics: excludeFromSemantics,
      onTap: onTap,
      onTapUp: onTapUp,
      onLongPress: onLongPress,
      onSecondaryTap: onSecondaryTap,
      borderRadius: borderRadius,
      customBorder: customBorder,
      child: child,
    ),
  );
}
