import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Controls are measured before the scrollable, in the same layout pass.
/// Scroll extents include the obscured area, but the content paints behind it.
class OrbitFrame extends StatelessWidget {
  const OrbitFrame({
    super.key,
    required this.body,
    this.top,
    this.bottom,
    this.protectTitle = false,
  });
  final bool protectTitle;
  final Widget body;
  final Widget? top, bottom;

  static EdgeInsets clearance(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Clearance>()?.padding ??
      EdgeInsets.zero;

  @override
  Widget build(BuildContext context) {
    final page = Theme.of(context).scaffoldBackgroundColor;
    Widget fade(bool upper) => IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: upper ? Alignment.topCenter : Alignment.bottomCenter,
            end: upper ? Alignment.bottomCenter : Alignment.topCenter,
            stops: const [0, .5, 1],
            colors: [
              page.withValues(alpha: .99),
              page.withValues(alpha: .81),
              page.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
    return CustomMultiChildLayout(
      delegate: _FloatingLayout(),
      children: [
        LayoutId(
          id: _Slot.content,
          child: LayoutBuilder(
            builder: (context, box) {
              final space = box as _ContentBounds;
              // Keep text selection, not just list painting, inside the editor's
              // real viewport. Leave the last strip of fade in the scrollable.
              final inset = protectTitle
                  ? math.max(0.0, space.padding.top - 10)
                  : 0.0;
              return Padding(
                padding: EdgeInsets.only(top: inset),
                child: _Clearance(
                  padding: space.padding.copyWith(
                    top: space.padding.top - inset,
                  ),
                  child: body,
                ),
              );
            },
          ),
        ),
        if (top != null) LayoutId(id: _Slot.upper, child: fade(true)),
        if (bottom != null) LayoutId(id: _Slot.lower, child: fade(false)),
        if (top != null) LayoutId(id: _Slot.top, child: top!),
        if (bottom != null) LayoutId(id: _Slot.bottom, child: bottom!),
      ],
    );
  }
}

class _Clearance extends InheritedWidget {
  const _Clearance({required this.padding, required super.child});
  final EdgeInsets padding;
  @override
  bool updateShouldNotify(_Clearance oldWidget) => padding != oldWidget.padding;
}

class _ContentBounds extends BoxConstraints {
  _ContentBounds(super.size, this.padding) : super.tight();
  final EdgeInsets padding;

  @override
  bool operator ==(Object other) =>
      other is _ContentBounds && other.padding == padding && super == other;
  @override
  int get hashCode => Object.hash(super.hashCode, padding);
}

enum _Slot { content, top, bottom, upper, lower }

class _FloatingLayout extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    double measure(_Slot id, _Slot fade, bool upper, double room) {
      if (!hasChild(id)) return 0;
      final extent = layoutChild(
        id,
        BoxConstraints(maxWidth: size.width, maxHeight: math.max(0, room)),
      );
      positionChild(
        id,
        Offset(
          (size.width - extent.width) / 2,
          upper ? 0 : size.height - extent.height,
        ),
      );
      final height = extent.height + (size.height > 310 ? 14.0 : 3.0);
      layoutChild(fade, BoxConstraints.tight(Size(size.width, height)));
      positionChild(fade, Offset(0, upper ? 0 : size.height - height));
      return height;
    }

    // On a phone with a landscape keyboard, a percentage alone can
    // cut through the title and its navigation target.
    final compact = size.width >= 560 && size.height < 200;
    final minimum = !hasChild(_Slot.bottom) ? 70.0 : 52.0;
    final top = measure(
      _Slot.top,
      _Slot.upper,
      true,
      compact
          ? math.min(size.height, math.max(minimum, size.height * .32))
          : size.height * .32,
    );
    final bottom = measure(
      _Slot.bottom,
      _Slot.lower,
      false,
      size.height - top - 6,
    );
    layoutChild(
      _Slot.content,
      _ContentBounds(size, EdgeInsets.only(top: top, bottom: bottom)),
    );
    positionChild(_Slot.content, Offset.zero);
  }

  @override
  bool shouldRelayout(_FloatingLayout oldDelegate) => false;
}

class OrbitRound extends StatelessWidget {
  const OrbitRound({super.key, required this.child, this.diameter = 40});
  final Widget child;
  final double diameter;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 48,
    child: Stack(
      alignment: Alignment.center,
      children: [
        IgnorePointer(
          child: SizedBox.square(
            dimension: diameter,
            child: Material(
              color: Theme.of(
                context,
              ).colorScheme.surface.withValues(alpha: .98),
              shadowColor: const Color(0x260d2336),
              elevation: 2,
              shape: CircleBorder(
                side: BorderSide(
                  color: Theme.of(
                    context,
                  ).colorScheme.outlineVariant.withValues(alpha: .72),
                ),
              ),
            ),
          ),
        ),
        Material(type: MaterialType.transparency, child: child),
      ],
    ),
  );
}
